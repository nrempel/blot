import AuthenticationServices
import Network
import SwiftUI

@MainActor
private final class SignInAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    let window: UIWindow

    init(window: UIWindow) { self.window = window }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { window }
}

@MainActor
final class Login: ObservableObject {
    @Published var busy = false
    private var session: ASWebAuthenticationSession?
    private var anchor: SignInAnchor?
    private var listener: NWListener?
    private var attempt: Attempt?
    private var pendingAuthorization: (account: Account, state: String)?
    private var timeout: Task<Void, Never>?
    private var exchange: Task<Void, Never>?
    private var generation = UUID()
    private var presentation = SignInPresentation()
    private var preparing = false
    #if DEBUG
        private var testingDenial: Bool {
            ProcessInfo.processInfo.arguments.contains("--check-loopback-denial")
                && ProcessInfo.processInfo.environment["BLOT_UI_TEST"].flatMap(UUID.init(uuidString:)) != nil
        }
    #endif
    private var completion: ((Result<String, Error>) -> Void)?

    func start(_ account: Account, completion: @escaping (Result<String, Error>) -> Void) {
        guard !busy else { return }
        busy = true
        self.completion = completion
        let id = generation
        presentation.begin(id)
        do {
            let configuration = NWParameters.tcp
            configuration.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let server = try NWListener(using: configuration)
            listener = server
            server.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.generation == id, self.presentation.awaitingCallback(id) else {
                        return
                    }
                    switch state {
                    case .ready:
                        guard !self.preparing, let port = self.listener?.port else { return }
                        self.preparing = true
                        do {
                            let redirect = "http://127.0.0.1:\(port)/auth/callback"
                            #if DEBUG
                                // The native test only exercises presentation. It never reads the Keychain,
                                // opens the provider or exchanges an authorization code.
                                if self.testingDenial {
                                    let flow = Attempt(
                                        generation: nil, registration: nil, savedClient: nil,
                                        host: "local-test",
                                        redirect: redirect, askAgain: false, identityHint: nil)
                                    guard let url = URL(string: "http://127.0.0.1:\(port)/local-test") else {
                                        throw Problem.invalid
                                    }
                                    self.present(flow, url: url)
                                    return
                                }
                            #endif
                            let flow = try await account.begin(redirect: redirect)
                            guard self.generation == id else {
                                await account.abandonAuthorization(state: flow.state)
                                return
                            }
                            self.pendingAuthorization = (account, flow.state)
                            self.present(flow, url: try flow.authorization())
                        } catch { if self.generation == id { self.end(.failure(error)) } }
                    case .failed: self.end(.failure(Problem("Couldn’t open the local sign-in callback.")))
                    default: break
                    }
                }
            }
            server.newConnectionHandler = { [weak self] connection in
                Task { @MainActor in
                    connection.start(queue: .main)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { connection.cancel() }
                    self?.read(connection, Data(), account, id)
                }
            }
            server.start(queue: .main)
            timeout = Task {
                do { try await Task.sleep(for: .seconds(300)) } catch { return }
                guard generation == id, presentation.awaitingCallback(id) else { return }
                end(.failure(Problem("Sign-in timed out. Your draft is saved.")))
            }
        } catch { end(.failure(error)) }
    }

    private func present(_ flow: Attempt, url: URL) {
        guard
            let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive && $0.keyWindow != nil })?.keyWindow
        else {
            end(.failure(Problem("Couldn’t open ChatGPT sign-in. Your draft is saved.")))
            return
        }
        attempt = flow
        let id = generation
        presentation.present(id)
        let anchor = SignInAnchor(window: window)
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: nil) { [weak self] _, error in
            Task { @MainActor in
                guard let self, self.generation == id, self.session != nil,
                    self.presentation.awaitingCallback(id)
                else { return }
                if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin {
                    self.session = nil
                    self.anchor = nil
                    self.dismissed()
                } else if let error = self.presentation.failure(.loadFailed, for: id) {
                    self.end(.failure(error))
                }
            }
        }
        self.anchor = anchor
        self.session = session
        session.presentationContextProvider = anchor
        session.prefersEphemeralWebBrowserSession = false
        if !session.start(), let error = presentation.failure(.loadFailed, for: id) {
            end(.failure(error))
        }
    }

    private func read(_ connection: NWConnection, _ buffer: Data, _ account: Account, _ id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
            [weak self] chunk, _, done, error in
            Task { @MainActor in
                guard let self, self.generation == id, self.session != nil, let flow = self.attempt,
                    let chunk, error == nil
                else {
                    connection.cancel()
                    return
                }
                let bytes = buffer + chunk
                let path: String
                switch BrowserRequest.read(bytes, redirect: flow.redirect) {
                case .incomplete:
                    if done { connection.cancel() } else { self.read(connection, bytes, account, id) }
                    return
                case .reject:
                    connection.cancel()
                    return
                case .get(let target): path = target
                }
                #if DEBUG
                    if self.testingDenial, path == "/local-test" {
                        let location = flow.redirect + "?error=access_denied&state=" + flow.state
                        let response =
                            "HTTP/1.1 302 Found\r\nLocation: " + location
                            + "\r\nCache-Control: no-store\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                        connection.send(
                            content: Data(response.utf8),
                            completion: .contentProcessed { _ in connection.cancel() })
                        return
                    }
                #endif
                guard
                    let result = Callback.receive(
                        path, state: flow.state, registered: flow.registration)
                else {
                    connection.cancel()
                    return
                }
                // Token exchange and key retrieval have their own network
                // timeouts. Never cancel an accepted return with the sign-in timer.
                self.presentation.receivedCallback()
                self.timeout?.cancel()
                self.timeout = nil
                self.attempt = nil
                self.listener?.cancel()
                connection.send(
                    content: BrowserRequest.acknowledgement,
                    completion: .contentProcessed { _ in connection.cancel() })
                switch result {
                case .failure(let problem):
                    self.end(.failure(problem))
                case .success(let callback):
                    #if DEBUG
                        guard !self.testingDenial else {
                            self.end(.failure(Problem.invalid))
                            return
                        }
                    #endif
                    #if targetEnvironment(simulator)
                        SessionMilestone.callback.record()
                    #endif
                    self.closeSession()
                    self.exchange = Task {
                        do {
                            let label = try await account.finish(flow, callback)
                            if self.generation == id { self.end(.success(label)) }
                        } catch {
                            if self.generation == id { self.end(.failure(error)) }
                        }
                    }
                }
            }
        }
    }

    private func closeSession() {
        guard let session else { return }
        var front = anchor?.window.rootViewController
        while let presented = front?.presentedViewController {
            front = presented
        }
        let browser = front?.presentingViewController == nil ? nil : front
        self.session = nil
        session.cancel()
        anchor = nil
        Task { [weak self, weak browser] in
            let deadline = ContinuousClock.now + .seconds(2)
            while browser?.presentingViewController != nil && ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(25))
            }
            self?.dismissed()
        }
    }

    private func dismissed() {
        #if targetEnvironment(simulator)
            SessionMilestone.browserClosed.record()
        #endif
        switch presentation.dismissed() {
        case .cancel: end(.failure(CancellationError()))
        case .deliver(let result): deliver(result)
        case .none: break
        }
    }

    private func end(_ result: Result<String, Error>) {
        generation = UUID()
        timeout?.cancel()
        exchange?.cancel()
        exchange = nil
        listener?.cancel()
        listener = nil
        // An accepted return reaches here after account.finish, including
        // failures before exchange. Only a still-pending state can be retired.
        if let pending = pendingAuthorization {
            pendingAuthorization = nil
            Task { await pending.account.abandonAuthorization(state: pending.state) }
        }
        attempt = nil
        preparing = false
        let ready = presentation.complete(result)
        closeSession()
        if let ready { deliver(ready) }
    }

    private func deliver(_ result: Result<String, Error>) {
        let callback = completion
        completion = nil
        busy = false
        callback?(result)
    }
}

#if DEBUG
    import AVFoundation
    import VisionKit

    /// Only instantiated after the person asks to scan and allows camera access.
    struct PairingCamera: UIViewControllerRepresentable {
        let finish: @MainActor (String?) -> Void

        static var supported: Bool { DataScannerViewController.isSupported }

        static func available() async -> Bool {
            guard supported, await AVCaptureDevice.requestAccess(for: .video) else { return false }
            return DataScannerViewController.isAvailable
        }

        func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let scanner = DataScannerViewController(
                recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
                recognizesMultipleItems: true, isHighFrameRateTrackingEnabled: false,
                isHighlightingEnabled: true)
            let coordinator = context.coordinator
            scanner.delegate = coordinator
            Task { @MainActor in
                guard coordinator.finish != nil else { return }
                do { try scanner.startScanning() } catch { coordinator.complete(scanner, nil) }
            }
            return scanner
        }

        func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}

        static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator)
        {
            coordinator.finish = nil
            scanner.delegate = nil
            scanner.stopScanning()
        }

        @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
            var finish: (@MainActor (String?) -> Void)?
            init(finish: @escaping @MainActor (String?) -> Void) { self.finish = finish }

            func complete(_ scanner: DataScannerViewController, _ code: String?) {
                guard let callback = finish else { return }
                finish = nil
                scanner.stopScanning()
                callback(code)
            }

            func dataScanner(_ scanner: DataScannerViewController, didTapOn item: RecognizedItem) {
                guard case .barcode(let barcode) = item else { return }
                complete(scanner, barcode.payloadStringValue)
            }

            func dataScanner(
                _ scanner: DataScannerViewController,
                becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable
            ) {
                complete(scanner, nil)
            }
        }
    }
#endif

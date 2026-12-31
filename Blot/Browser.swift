import Network
import SafariServices
import SwiftUI

struct Browser: UIViewControllerRepresentable, Identifiable {
    var id = UUID()
    let url: URL
    @Environment(\.dismiss) private var dismiss

    init(url: URL) { self.url = url }

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let browser = SFSafariViewController(url: url)
        browser.delegate = context.coordinator
        #if BLOT_SIGN_IN_CHECK && targetEnvironment(simulator)
            context.coordinator.record("presented")
        #endif
        return browser
    }

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    @MainActor
    final class Coordinator: NSObject, SFSafariViewControllerDelegate {
        private let dismiss: DismissAction

        init(dismiss: DismissAction) { self.dismiss = dismiss }

        // Safari's Done button must also unwind the SwiftUI sheet so that
        // Login.dismissed() can retire a pending listener and release the composer.
        nonisolated func safariViewControllerDidFinish(_ controller: SFSafariViewController) {
            Task { @MainActor in self.dismiss() }
        }

        #if BLOT_SIGN_IN_CHECK && targetEnvironment(simulator)
            // The remote Safari view may be invisible to XCTest. Only fixed flags
            // leave this delegate. Never record a URL, state or browser content.
            nonisolated func record(_ stage: String) {
                let file = URL.cachesDirectory.appending(path: "blot-check-" + stage)
                try? Data().write(to: file)
            }

            nonisolated func safariViewController(
                _ controller: SFSafariViewController, didCompleteInitialLoad didLoadSuccessfully: Bool
            ) {
                record(didLoadSuccessfully ? "loaded" : "load-failed")
            }

            nonisolated func safariViewController(
                _ controller: SFSafariViewController, initialLoadDidRedirectTo url: URL
            ) {
                record("redirected")
            }
        #endif
    }
    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}
}

/// Safari stays over the foreground app while a single loopback listener awaits the redirect.
@MainActor
final class Login: ObservableObject {
    @Published var browser: Browser?
    @Published var busy = false
    private var listener: NWListener?
    private var attempt: Attempt?
    private var timeout: Task<Void, Never>?
    private var exchange: Task<Void, Never>?
    private var generation = UUID()
    private var waitingForDismissal = false
    private var pendingResult: Result<String, Error>?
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
        do {
            let configuration = NWParameters.tcp
            configuration.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let server = try NWListener(using: configuration)
            listener = server
            server.stateUpdateHandler = { [weak self] state in
                Task { @MainActor in
                    guard let self, self.generation == id else { return }
                    switch state {
                    case .ready:
                        guard !self.preparing, let port = self.listener?.port else { return }
                        self.preparing = true
                        do {
                            let redirect = "http://127.0.0.1:\(port)/auth/callback"
                            #if DEBUG
                                // The native test only exercises refusal. It never reads the Keychain,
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
                            guard self.generation == id else { return }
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
                try? await Task.sleep(for: .seconds(300))
                if generation == id { end(.failure(Problem("Sign-in timed out. Your draft is saved."))) }
            }
        } catch { end(.failure(error)) }
    }

    private func present(_ flow: Attempt, url: URL) {
        attempt = flow
        waitingForDismissal = true
        browser = Browser(url: url)
    }

    private func read(_ connection: NWConnection, _ buffer: Data, _ account: Account, _ id: UUID) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) {
            [weak self] chunk, _, done, error in
            Task { @MainActor in
                guard let self, self.generation == id, let flow = self.attempt,
                    let chunk, error == nil
                else {
                    connection.cancel()
                    return
                }
                let bytes = buffer + chunk
                guard bytes.count <= 16384 else {
                    connection.cancel()
                    return
                }
                let request = String(decoding: bytes, as: UTF8.self)
                guard request.contains("\r\n\r\n") else {
                    if !done { self.read(connection, bytes, account, id) }
                    return
                }
                let parts = request.prefix(while: { !$0.isNewline }).split(separator: " ")
                guard parts.count == 3, parts[0] == "GET" else {
                    connection.cancel()
                    return
                }
                #if DEBUG
                    if self.testingDenial, parts[1] == "/local-test" {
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
                        String(parts[1]), state: flow.state, registered: flow.registration)
                else {
                    connection.cancel()
                    return
                }
                self.attempt = nil
                self.listener?.cancel()
                let response =
                    "HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nReturn to Blot."
                connection.send(
                    content: Data(response.utf8),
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
                    self.browser = nil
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

    func dismissed() {
        waitingForDismissal = false
        if let result = pendingResult {
            pendingResult = nil
            deliver(result)
        } else if busy && exchange == nil {
            end(.failure(CancellationError()))
        }
    }

    private func end(_ result: Result<String, Error>) {
        generation = UUID()
        timeout?.cancel()
        exchange?.cancel()
        exchange = nil
        listener?.cancel()
        listener = nil
        attempt = nil
        preparing = false
        browser = nil
        // Avoid presenting an alert or swapping workspaces underneath Safari.
        if waitingForDismissal { pendingResult = result } else { deliver(result) }
    }

    private func deliver(_ result: Result<String, Error>) {
        let callback = completion
        completion = nil
        busy = false
        callback?(result)
    }
}

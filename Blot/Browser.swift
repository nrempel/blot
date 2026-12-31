import Network
import SafariServices
import SwiftUI

struct Browser: UIViewControllerRepresentable, Identifiable {
    var id = UUID()
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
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
                        guard let port = self.listener?.port else { return }
                        do {
                            let flow = try await account.begin(
                                redirect: "http://127.0.0.1:\(port)/auth/callback")
                            guard self.generation == id else { return }
                            self.attempt = flow
                            self.browser = Browser(url: try flow.authorization())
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
                do {
                    let callback = try Callback(
                        String(parts[1]), state: flow.state, registered: flow.registration)
                    self.attempt = nil
                    self.listener?.cancel()
                    let response =
                        "HTTP/1.1 200 OK\r\nCache-Control: no-store\r\nConnection: close\r\n\r\nReturn to Blot."
                    connection.send(
                        content: Data(response.utf8),
                        completion: .contentProcessed { _ in connection.cancel() })
                    self.browser = nil
                    self.exchange = Task {
                        do {
                            let label = try await account.finish(flow, callback)
                            if self.generation == id { self.end(.success(label)) }
                        } catch {
                            if self.generation == id { self.end(.failure(error)) }
                        }
                    }
                } catch {
                    connection.cancel()
                    if (error as? Problem)?.message == Problem.denied.message { self.end(.failure(error)) }
                }
            }
        }
    }

    func dismissed() {
        if busy && exchange == nil { end(.failure(CancellationError())) }
    }

    private func end(_ result: Result<String, Error>) {
        generation = UUID()
        timeout?.cancel()
        exchange?.cancel()
        exchange = nil
        listener?.cancel()
        listener = nil
        attempt = nil
        browser = nil
        busy = false
        completion?(result)
        completion = nil
    }
}

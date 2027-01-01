import Foundation

#if os(Linux)
    import FoundationNetworking
    import Glibc
#else
    import Darwin
#endif

/// One ephemeral loopback port per test attempt. The first request emulates
/// a browser redirect. The second goes through Blot's actual HTTP decoder.
final class CallbackListener {
    private let fd: Int32
    let redirect: String

    init() throws {
        #if os(Linux)
            let stream = Int32(SOCK_STREAM.rawValue)
        #else
            let stream = SOCK_STREAM
        #endif
        let descriptor = socket(AF_INET, stream, 0)
        guard descriptor >= 0 else { throw Problem.invalid }
        var local = sockaddr_in()
        #if !os(Linux)
            local.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        local.sin_family = sa_family_t(AF_INET)
        local.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let ready = withUnsafeMutablePointer(to: &local) { address in
            address.withMemoryRebound(to: sockaddr.self, capacity: 1) { pointer in
                bind(descriptor, pointer, size) == 0 && listen(descriptor, 2) == 0
                    && getsockname(descriptor, pointer, &size) == 0
            }
        }
        guard ready else {
            close(descriptor)
            throw Problem.invalid
        }
        fd = descriptor
        redirect = "http://127.0.0.1:\(UInt16(bigEndian: local.sin_port))/auth/callback"
    }

    deinit { close(fd) }

    private func wait(_ socket: Int32) throws {
        var watch = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
        guard poll(&watch, 1, 5000) == 1 else { throw Problem.invalid }
    }

    private func serve(_ reply: (String) throws -> Data) throws {
        try wait(fd)
        let client = accept(fd, nil, nil)
        guard client >= 0 else { throw Problem.invalid }
        let handle = FileHandle(fileDescriptor: client, closeOnDealloc: true)
        defer { try? handle.close() }
        var bytes = Data()
        while true {
            try wait(client)
            var buffer = [UInt8](repeating: 0, count: 53)
            let count = recv(client, &buffer, buffer.count, 0)
            guard count > 0 else { throw Problem.invalid }
            bytes.append(contentsOf: buffer.prefix(count))
            switch BrowserRequest.read(bytes, redirect: redirect) {
            case .incomplete: continue
            case .reject: throw Problem.invalid
            case .get(let path):
                try handle.write(contentsOf: reply(path))
                return
            }
        }
    }

    func receive(_ flow: Attempt, query: String) async throws -> Result<Callback, Problem> {
        guard flow.redirect == redirect, !query.contains(where: { $0.isNewline }) else {
            throw Problem.invalid
        }
        let url = URL(string: redirect)!.deletingLastPathComponent().appendingPathComponent("start")
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = 10
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let result = Task.detached { try await session.data(from: url) }
        try serve { path in
            guard path == "/auth/start" else { throw Problem.invalid }
            return Data(
                ("HTTP/1.1 302 Found\r\nLocation: " + redirect + "?state=" + flow.state + "&" + query
                    + "\r\nCache-Control: no-store\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").utf8)
        }
        var received: Result<Callback, Problem>?
        try serve { path in
            received = Callback.receive(path, state: flow.state, registered: flow.registration)
            return BrowserRequest.acknowledgement
        }
        let (data, response) = try await result.value
        guard let received, (response as? HTTPURLResponse)?.statusCode == 200,
            data == Data("Return to Blot.".utf8)
        else { throw Problem.invalid }
        return received
    }

    static func checkFraming() {
        let redirect = "http://127.0.0.1:5421/auth/callback"
        let path = "/auth/callback?code=a%2Bb&state=fixture"
        let request = "GET " + path + " HTTP/1.1\r\n"
        let host = "hOsT: 127.0.0.1:5421\r\n"
        let wire = Data((request + host + "Accept: */*\r\n\r\n").utf8)
        for cut in wire.indices {
            assert(BrowserRequest.read(wire.prefix(cut), redirect: redirect) == .incomplete)
        }
        assert(BrowserRequest.read(wire, redirect: redirect) == .get(path))
        for headers in [
            "", host + host, "Host: localhost:5421\r\n", "Host: 127.0.0.1:5422\r\n",
            host + "Content-Length: 8\r\n", host + "Transfer-Encoding: chunked\r\n",
        ] {
            assert(
                BrowserRequest.read(Data((request + headers + "\r\n").utf8), redirect: redirect) == .reject)
        }
        assert(BrowserRequest.read(wire + wire, redirect: redirect) == .reject)
        assert(BrowserRequest.read(Data(repeating: 65, count: 16385), redirect: redirect) == .reject)
    }
}

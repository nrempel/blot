import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What one `open_page` call did. Shown in Review activity.
struct PageReceipt: Codable, Equatable {
    /// A validated public name. Nil when the address was unusable.
    let host: String?
    /// The address that was read, or the one requested when nothing was read.
    let url: String?
    var status: Int?
    var bytes: Int?
    var failure: String?

    var title: String {
        (failure == nil ? "Opened " : "Couldn’t open ") + (host ?? "that address")
    }
}

struct PageOutcome: Equatable {
    let receipt: PageReceipt
    /// The function output sent to the model.
    let content: String
}

/// The model asked for a page in a channel where the person hasn't allowed it.
struct PagePermission: Error {
    let host: String?
}

/// One read-only fetch of a public page. Every destination rule is enforced
/// here, outside the model, before each request and on each redirect.
struct PageReader {
    struct Reply {
        let status: Int
        /// Header names in lower case.
        let headers: [String: String]
        let body: Data
        /// The address the connection reached, 4 or 16 bytes.
        let remote: [UInt8]?
    }

    static let callCap = 5
    static let sizeLimit = 2_000_000
    static let redirectLimit = 3
    static let types = ["text/html", "text/plain", "application/json"]
    private static let localSuffixes: Set<String> = [
        "local", "localhost", "internal", "intranet", "lan", "home", "corp", "arpa", "test", "invalid",
        "example", "onion",
    ]

    /// Every address the name currently resolves to.
    let resolve: (String) async throws -> [[UInt8]]
    /// One GET without cookies, credentials or redirects. Stops reading once
    /// the body exceeds the limit.
    let fetch: (URL, Int) async throws -> Reply

    enum Failure: Error, Equatable {
        case address, unmentioned, unresolved, notPublic, redirects, redirect
        case status(Int)
        case type, size, timeout, connection, empty

        var reason: String {
            switch self {
            case .address: "only public HTTPS addresses can be opened"
            case .unmentioned: "that address doesn’t appear in this conversation"
            case .unresolved: "the name couldn’t be found"
            case .notPublic: "it doesn’t lead to a public address"
            case .redirects: "it redirected more than \(PageReader.redirectLimit) times"
            case .redirect: "it redirected somewhere Blot won’t open"
            case .status(let code): "the site answered with status \(code)"
            case .type: "it isn’t a web page, plain text or JSON"
            case .size: "it is larger than 2 MB"
            case .timeout: "the site took too long to answer"
            case .connection: "the connection failed"
            case .empty: "no readable text was found"
            }
        }
    }

    /// A public HTTPS page address on the default port, without credentials.
    static func destination(_ address: String) -> (url: URL, host: String)? {
        guard address.utf8.count <= 2048, !address.contains(where: { $0.isWhitespace }),
            var parts = URLComponents(string: address)
        else { return nil }
        parts.fragment = nil
        guard let url = parts.url, let host = Untrusted.publicHost(url), url.port == nil || url.port == 443,
            let suffix = host.split(separator: ".").last, !localSuffixes.contains(String(suffix))
        else { return nil }
        return (url, host)
    }

    /// The model may only open addresses the person or their attached
    /// context already contains, so it cannot compose one that carries
    /// channel content to another site.
    /// The whole address must match one the text contains: same host and
    /// the same path and query, compared after percent decoding.
    static func mentioned(_ url: URL, in texts: [String]) -> Bool {
        func key(_ text: Substring) -> String? {
            var rest = text
            if let scheme = rest.range(of: "://") {
                guard rest[..<scheme.lowerBound].lowercased() == "https" else { return nil }
                rest = rest[scheme.upperBound...]
            }
            if let mark = rest.firstIndex(of: "#") { rest = rest[..<mark] }
            while rest.hasSuffix("/") { rest = rest.dropLast() }
            guard !rest.isEmpty else { return nil }
            let split = rest.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? rest.endIndex
            let path = String(rest[split...])
            return rest[..<split].lowercased()
                + (path.removingPercentEncoding ?? path).precomposedStringWithCanonicalMapping
        }
        guard let wanted = key(Substring(url.absoluteString)) else { return false }
        for text in texts {
            for word in text.split(whereSeparator: { $0.isWhitespace || "<>\"`“”«»".contains($0) }) {
                // A link can sit inside Markdown or end a sentence.
                var candidate = word
                if let scheme = candidate.range(of: "https://", options: .caseInsensitive) {
                    candidate = candidate[scheme.lowerBound...]
                } else {
                    candidate = candidate.drop(while: { "([{'‘’".contains($0) })
                }
                while !candidate.isEmpty {
                    if key(candidate) == wanted { return true }
                    guard let last = candidate.last, ".,;:!?)]}'‘’".contains(last) else { break }
                    candidate = candidate.dropLast()
                }
            }
        }
        return false
    }

    /// Globally routable unicast only. Embedded IPv4 addresses are checked
    /// as IPv4 so a mapped or translated form cannot reach a private network.
    static func isPublic(_ address: [UInt8]) -> Bool {
        if address.count == 4 {
            let (a, b, c) = (address[0], address[1], address[2])
            switch a {
            case 0, 10, 127: return false
            case 100: return !(64...127).contains(b)
            case 169: return b != 254
            case 172: return !(16...31).contains(b)
            case 192:
                if b == 168 || (b == 0 && (c == 0 || c == 2)) || (b == 88 && c == 99) { return false }
                return true
            case 198: return !(b == 18 || b == 19 || (b == 51 && c == 100))
            case 203: return !(b == 0 && c == 113)
            default: return a < 224
            }
        }
        guard address.count == 16 else { return false }
        let head = Array(address[..<12])
        // IPv4-mapped, IPv4-compatible and the NAT64 well-known prefix.
        if head == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF] || head == [UInt8](repeating: 0, count: 12)
            || head == [0, 0x64, 0xFF, 0x9B, 0, 0, 0, 0, 0, 0, 0, 0]
        {
            return isPublic(Array(address[12...]))
        }
        // Only 2000::/3 is global unicast. Refuse tunnels and documentation.
        guard address[0] & 0xE0 == 0x20 else { return false }
        if address[0] == 0x20 && address[1] == 0x02 { return false }
        if address[0] == 0x20 && address[1] == 0x01 && address[2] == 0 && address[3] == 0 { return false }
        if address[0] == 0x20 && address[1] == 0x01 && address[2] == 0x0D && address[3] == 0xB8 {
            return false
        }
        return true
    }

    /// Never throws for a page problem. Only cancellation escapes.
    func open(_ address: String, mentionedIn texts: [String], now: Date = .now) async throws -> PageOutcome {
        guard let first = Self.destination(address) else { return Self.failed(nil, nil, .address) }
        guard Self.mentioned(first.url, in: texts) else {
            return Self.failed(first.host, first.url, .unmentioned)
        }
        do {
            var (url, host) = first
            var hops = 0
            while true {
                try Task.checkCancellation()
                let addresses: [[UInt8]]
                do { addresses = try await resolve(host) } catch is CancellationError {
                    throw CancellationError()
                } catch { throw Failure.unresolved }
                guard !addresses.isEmpty else { throw Failure.unresolved }
                // One private answer is enough to refuse. A name that mixes
                // public and private addresses is how rebinding starts.
                guard addresses.allSatisfy(Self.isPublic) else { throw Failure.notPublic }
                let reply: Reply
                do { reply = try await fetch(url, Self.sizeLimit) } catch is CancellationError {
                    throw CancellationError()
                } catch let error as URLError where error.code == .cancelled {
                    throw CancellationError()
                } catch let error as URLError where error.code == .timedOut {
                    throw Failure.timeout
                } catch { throw Failure.connection }
                try Task.checkCancellation()
                // The name can change between the lookup and the connection.
                guard let remote = reply.remote, Self.isPublic(remote) else { throw Failure.notPublic }
                if [301, 302, 303, 307, 308].contains(reply.status) {
                    hops += 1
                    guard hops <= Self.redirectLimit else { throw Failure.redirects }
                    guard let location = reply.headers["location"],
                        let target = URL(string: location, relativeTo: url)?.absoluteString,
                        let next = Self.destination(target)
                    else { throw Failure.redirect }
                    (url, host) = next
                    continue
                }
                guard reply.status == 200 else { throw Failure.status(reply.status) }
                let header = (reply.headers["content-type"] ?? "").lowercased().split(separator: ";")
                let type = header.first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
                guard Self.types.contains(type) else { throw Failure.type }
                let declared = reply.headers["content-length"].flatMap { Int($0) } ?? 0
                guard reply.body.count <= Self.sizeLimit, declared <= Self.sizeLimit else {
                    throw Failure.size
                }
                let charset = header.dropFirst().lazy.map { $0.trimmingCharacters(in: .whitespaces) }
                    .first { $0.hasPrefix("charset=") }?.dropFirst(8).trimmingCharacters(
                        in: CharacterSet(charactersIn: "\"' "))
                let decoded = PageText.decode(reply.body, charset: charset)
                let bounded = PageText.bounded(
                    type == "text/html" ? PageText.readable(html: decoded) : decoded)
                let text = bounded.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw Failure.empty }
                let evidence = ConnectorEvidence(
                    connector: host, tool: "open_page", text: text, links: [url], partial: bounded.partial,
                    fetched: now)
                return PageOutcome(
                    receipt: PageReceipt(
                        host: host, url: url.absoluteString, status: reply.status, bytes: reply.body.count),
                    content: evidence.modelContent)
            }
        } catch let failure as Failure {
            return Self.failed(first.host, first.url, failure)
        }
    }

    private static func failed(_ host: String?, _ url: URL?, _ failure: Failure) -> PageOutcome {
        var receipt = PageReceipt(host: host, url: url?.absoluteString)
        receipt.failure = failure.reason
        if case .status(let code) = failure { receipt.status = code }
        return PageOutcome(
            receipt: receipt,
            content: receipt.title + ": " + failure.reason
                + ". Nothing was read. Say so plainly and never guess what the page contains.")
    }
}

/// Plain text a person could read on the page. Nothing is executed or loaded.
enum PageText {
    private static let raw: Set<String> = ["script", "style"]
    private static let dropped: Set<String> = [
        "noscript", "template", "svg", "math", "iframe", "object", "canvas", "audio", "video", "select",
        "textarea", "dialog",
    ]
    private static let void: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "source", "track", "wbr",
    ]
    private static let blocks: Set<String> = [
        "address", "article", "aside", "blockquote", "body", "br", "dd", "details", "div", "dl", "dt",
        "fieldset", "figcaption", "figure", "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header",
        "hr", "li", "main", "nav", "ol", "p", "pre", "section", "summary", "table", "title", "tr", "ul",
    ]
    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–",
        "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "copy": "©",
        "reg": "®", "trade": "™",
    ]

    static func decode(_ data: Data, charset: String?) -> String {
        if let charset = charset?.lowercased(), ["iso-8859-1", "latin1", "windows-1252"].contains(charset),
            let text = String(data: data, encoding: .windowsCP1252)
        {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    /// Removes characters a review cannot show and cuts to the evidence limit.
    static func bounded(_ text: String) -> (text: String, partial: Bool) {
        let shown = String(
            String.UnicodeScalarView(
                Untrusted.visible(text).unicodeScalars.filter { scalar in
                    if scalar == "\n" || scalar == "\t" { return true }
                    if [0x200B, 0x2060, 0xFEFF, 0x00AD].contains(scalar.value) { return false }
                    return scalar.properties.generalCategory != .control
                }))
        guard shown.utf8.count > ConnectorEvidence.limit else { return (shown, false) }
        var size = 0
        var end = shown.startIndex
        for index in shown.indices {
            size += shown[index].utf8.count
            if size > ConnectorEvidence.limit { break }
            end = shown.index(after: index)
        }
        return (String(shown[..<end]), true)
    }

    static func unescape(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            let tail = rest[rest.index(after: start)...]
            guard let end = tail.prefix(12).firstIndex(of: ";") else {
                result.append("&")
                rest = tail
                continue
            }
            let name = tail[..<end]
            var value = entities[String(name)]
            if name.hasPrefix("#") {
                let digits = name.dropFirst()
                let code =
                    digits.hasPrefix("x") || digits.hasPrefix("X")
                    ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
                value = code.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
            }
            guard let value else {
                result.append("&")
                rest = tail
                continue
            }
            result += value
            rest = tail[tail.index(after: end)...]
        }
        return result + rest
    }

    private static let optionalEnd: Set<String> = ["li", "dt", "dd", "tr", "td", "th", "option"]

    private static func hides(_ attributes: [String: String]) -> Bool {
        if attributes["hidden"] != nil { return true }
        if attributes["aria-hidden"]?.trimmingCharacters(in: .whitespaces).lowercased() == "true" {
            return true
        }
        guard let style = attributes["style"]?.lowercased().filter({ !$0.isWhitespace }) else { return false }
        return style.contains(
            #/(?:^|;)(?:display:none|visibility:(?:hidden|collapse)|(?:opacity|font-size|(?:max-)?(?:height|width)):0(?![.\d]))/#
        )
    }

    /// Drops scripts, styles, embedded content and elements hidden by their
    /// own attributes. Styles from a stylesheet are not evaluated.
    static func readable(html: String) -> String {
        let bytes = Array(html.utf8)
        let count = bytes.count
        var out = [UInt8]()
        out.reserveCapacity(count / 2)
        // Open elements inside a dropped one, outermost first.
        var skipping = [String]()
        var index = 0
        func letter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        func space(_ byte: UInt8) -> Bool { byte == 32 || (9...13).contains(byte) }
        func find(_ needle: [UInt8], from start: Int) -> Int? {
            guard count >= needle.count, start <= count - needle.count else { return nil }
            var at = start
            while at <= count - needle.count {
                var matched = true
                for offset in needle.indices where bytes[at + offset] | 0x20 != needle[offset] | 0x20 {
                    matched = false
                    break
                }
                if matched { return at }
                at += 1
            }
            return nil
        }
        while index < count {
            let byte = bytes[index]
            guard byte == 60 else {
                if skipping.isEmpty { out.append(byte) }
                index += 1
                continue
            }
            if index + 3 < count, bytes[index + 1] == 33, bytes[index + 2] == 45, bytes[index + 3] == 45 {
                index = find(Array("-->".utf8), from: index + 4).map { $0 + 3 } ?? count
                continue
            }
            var cursor = index + 1
            let closing = cursor < count && bytes[cursor] == 47
            if closing { cursor += 1 }
            guard cursor < count, letter(bytes[cursor]) || (!closing && [33, 63].contains(bytes[cursor]))
            else {
                if skipping.isEmpty { out.append(byte) }
                index += 1
                continue
            }
            let nameStart = cursor
            while cursor < count, !space(bytes[cursor]), bytes[cursor] != 62, bytes[cursor] != 47 {
                cursor += 1
            }
            let name = String(decoding: bytes[nameStart..<cursor], as: UTF8.self).lowercased()
            var attributes = [String: String]()
            var selfClosing = false
            while cursor < count, bytes[cursor] != 62 {
                if space(bytes[cursor]) || bytes[cursor] == 47 {
                    selfClosing = bytes[cursor] == 47
                    cursor += 1
                    continue
                }
                selfClosing = false
                let keyStart = cursor
                while cursor < count, !space(bytes[cursor]), ![61, 62, 47].contains(bytes[cursor]) {
                    cursor += 1
                }
                let key = String(decoding: bytes[keyStart..<cursor], as: UTF8.self).lowercased()
                while cursor < count, space(bytes[cursor]) { cursor += 1 }
                var value = ""
                if cursor < count, bytes[cursor] == 61 {
                    cursor += 1
                    while cursor < count, space(bytes[cursor]) { cursor += 1 }
                    if cursor < count, bytes[cursor] == 34 || bytes[cursor] == 39 {
                        let quote = bytes[cursor]
                        let valueStart = cursor + 1
                        cursor = valueStart
                        while cursor < count, bytes[cursor] != quote { cursor += 1 }
                        value = String(decoding: bytes[valueStart..<cursor], as: UTF8.self)
                        if cursor < count { cursor += 1 }
                    } else {
                        let valueStart = cursor
                        while cursor < count, !space(bytes[cursor]), bytes[cursor] != 62 { cursor += 1 }
                        value = String(decoding: bytes[valueStart..<cursor], as: UTF8.self)
                    }
                }
                if cursor == keyStart {
                    cursor += 1
                } else if attributes[key] == nil {
                    attributes[key] = unescape(value)
                }
            }
            index = min(cursor + 1, count)
            if name.hasPrefix("!") || name.hasPrefix("?") { continue }
            if !closing, raw.contains(name) {
                // Raw text can contain anything that looks like markup.
                let end = find(Array(("</" + name).utf8), from: index) ?? count
                index = find([62], from: end).map { $0 + 1 } ?? count
                continue
            }
            // Only foreign elements close themselves. HTML ignores the slash.
            let empty = void.contains(name) || (selfClosing && (name == "svg" || name == "math"))
            if !skipping.isEmpty {
                if closing {
                    if let open = skipping.lastIndex(of: name) {
                        skipping.removeSubrange(open...)
                    } else if optionalEnd.contains(skipping[0]) {
                        // The parent closed an element whose end tag was omitted.
                        skipping = []
                    }
                    if skipping.isEmpty { out.append(10) }
                    continue
                }
                // A sibling ends an element whose end tag was omitted.
                if optionalEnd.contains(name), skipping.last == name { skipping.removeLast() }
                guard skipping.isEmpty else {
                    if !empty { skipping.append(name) }
                    continue
                }
                out.append(10)
            }
            if !closing, dropped.contains(name) || hides(attributes) {
                if !empty { skipping = [name] }
                continue
            }
            if blocks.contains(name) {
                out.append(10)
            } else if name == "td" || name == "th" {
                out.append(32)
            }
        }
        var lines = [String]()
        for line in unescape(String(decoding: out, as: UTF8.self)).split(
            omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        {
            let words = line.split(whereSeparator: { $0.isWhitespace || $0 == "\u{00A0}" })
            if words.isEmpty {
                if lines.last?.isEmpty == false { lines.append("") }
            } else {
                lines.append(words.joined(separator: " "))
            }
        }
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }
}

#if !canImport(Darwin)
    extension PageReader {
        /// Pages are only opened on Apple devices.
        static let system = PageReader(
            resolve: { _ in throw URLError(.cannotFindHost) },
            fetch: { _, _ in throw URLError(.cannotConnectToHost) })
    }
#else
    extension PageReader {
        /// The system resolver and a cookie-free session that follows nothing.
        static let system = PageReader(resolve: PageTransfer.addresses, fetch: PageTransfer.get)
    }

    /// One request on its own ephemeral session: no cookies, cache, stored
    /// credentials, proxy or redirects.
    final class PageTransfer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let limit: Int
        private var body = Data()
        private var response: HTTPURLResponse?
        private var remote: [UInt8]?
        private var stopped = false
        private var continuation: CheckedContinuation<PageReader.Reply, Error>?

        private init(limit: Int) { self.limit = limit }

        static func get(_ url: URL, limit: Int) async throws -> PageReader.Reply {
            let transfer = PageTransfer(limit: limit)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            configuration.urlCredentialStorage = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.connectionProxyDictionary = [:]
            configuration.timeoutIntervalForRequest = 10
            configuration.timeoutIntervalForResource = 20
            let session = URLSession(configuration: configuration, delegate: transfer, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue(PageReader.types.joined(separator: ", "), forHTTPHeaderField: "Accept")
            request.setValue("Blot-iOS", forHTTPHeaderField: "User-Agent")
            let task = session.dataTask(with: request)
            return try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    transfer.continuation = continuation
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            // Each hop is validated and resolved again before it is requested.
            completionHandler(nil)
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
            completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
        ) {
            // Standard certificate checks only. Never answer a login or
            // client-certificate request.
            let trust = challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            completionHandler(trust ? .performDefaultHandling : .cancelAuthenticationChallenge, nil)
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            self.response = response as? HTTPURLResponse
            let type = (self.response?.mimeType ?? "").lowercased()
            let wanted =
                self.response?.statusCode == 200 && PageReader.types.contains(type)
                && response.expectedContentLength <= Int64(limit)
            // Headers alone decide a refusal, so the body is not downloaded.
            stopped = !wanted
            completionHandler(wanted ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !stopped else { return }
            body.append(data.prefix(limit + 1 - body.count))
            if body.count > limit {
                stopped = true
                dataTask.cancel()
            }
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics
        ) {
            remote = metrics.transactionMetrics.last?.remoteAddress.flatMap(Self.bytes)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let continuation else { return }
            self.continuation = nil
            guard let response, error == nil || stopped else {
                continuation.resume(throwing: error ?? URLError(.badServerResponse))
                return
            }
            var headers = [String: String]()
            for (name, value) in response.allHeaderFields {
                if let name = name as? String, let value = value as? String {
                    headers[name.lowercased()] = value
                }
            }
            continuation.resume(
                returning: PageReader.Reply(
                    status: response.statusCode, headers: headers, body: body, remote: remote))
        }

        private static func bytes(_ text: String) -> [UInt8]? {
            let address = String(text.prefix { $0 != "%" })
            var four = in_addr()
            if inet_pton(AF_INET, address, &four) == 1 {
                return withUnsafeBytes(of: &four) { Array($0) }
            }
            var six = in6_addr()
            guard inet_pton(AF_INET6, address, &six) == 1 else { return nil }
            return withUnsafeBytes(of: &six) { Array($0) }
        }

        /// Gives up after five seconds. The lookup itself cannot be cancelled.
        static func addresses(_ host: String) async throws -> [[UInt8]] {
            let once = NSLock()
            var finished = false
            return try await withCheckedThrowingContinuation { continuation in
                func finish(_ result: Result<[[UInt8]], Error>) {
                    once.lock()
                    defer { once.unlock() }
                    guard !finished else { return }
                    finished = true
                    continuation.resume(with: result)
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                    finish(.failure(URLError(.timedOut)))
                }
                DispatchQueue.global().async {
                    var hints = addrinfo()
                    hints.ai_socktype = SOCK_STREAM
                    var list: UnsafeMutablePointer<addrinfo>?
                    guard getaddrinfo(host, nil, &hints, &list) == 0 else {
                        finish(.failure(URLError(.cannotFindHost)))
                        return
                    }
                    defer { freeaddrinfo(list) }
                    var found = [[UInt8]]()
                    var entry = list
                    while let current = entry, found.count < 32 {
                        let info = current.pointee
                        if info.ai_family == AF_INET, let address = info.ai_addr {
                            address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                                var value = $0.pointee.sin_addr
                                found.append(withUnsafeBytes(of: &value) { Array($0) })
                            }
                        } else if info.ai_family == AF_INET6, let address = info.ai_addr {
                            address.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                                var value = $0.pointee.sin6_addr
                                found.append(withUnsafeBytes(of: &value) { Array($0) })
                            }
                        } else {
                            found.append([])
                        }
                        entry = info.ai_next
                    }
                    finish(.success(found))
                }
            }
        }
    }
#endif

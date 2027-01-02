import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One public, stateless MCP endpoint. No model credentials, cookies, endpoint
/// overrides, server-initiated actions or dynamically selected tool names.
struct Documentation {
    typealias Read = (URLRequest) async throws -> (Data, URLResponse)
    private typealias Object = [String: Any]
    private let read: Read
    private let version = "2025-11-25"
    private let endpoint = URL(string: "https://developers.openai.com/mcp")!
    private let invalid = Problem("OpenAI Docs returned an unexpected response. Nothing was attached.")

    private static let maximum = 4 * 1024 * 1024
    private static let oversized = Problem("This documentation page is too large. Choose a shorter guide.")

    init(
        read: @escaping Read = { request in
            #if os(iOS)
                let (bytes, response) = try await NoRedirect.session.bytes(for: request)
                defer { bytes.task.cancel() }
                guard response.expectedContentLength <= Documentation.maximum else {
                    throw Documentation.oversized
                }
                var data = Data()
                for try await byte in bytes {
                    guard data.count < Documentation.maximum else { throw Documentation.oversized }
                    data.append(byte)
                }
                return (data, response)
            #else
                return try await NoRedirect.session.data(for: request)
            #endif
        }
    ) {
        self.read = read
    }

    struct Page: Identifiable, Equatable {
        let title: String
        let url: URL
        var id: URL { url }

        fileprivate init?(_ hit: [String: Any]) {
            guard let address = hit["url_without_anchor"] as? String,
                let url = Documentation.link(address),
                let headings = hit["hierarchy"] as? [String: Any],
                let heading = headings["lvl1"] as? String, heading.utf8.count <= 512
            else { return nil }
            let title = Untrusted.line(heading)
            guard !title.isEmpty else { return nil }
            self.title = title
            self.url = url
        }
    }

    static func link(_ address: String) -> URL? {
        guard address.utf8.count <= 2048,
            let url = URL(string: address), url.absoluteString == address, url.scheme == "https",
            let host = url.host,
            ["developers.openai.com", "platform.openai.com", "learn.chatgpt.com"].contains(host),
            url.user == nil, url.password == nil, url.port == nil, url.query == nil,
            url.fragment == nil, !url.path.isEmpty
        else { return nil }
        return url
    }

    /// Whether a draft names a page here, so the add sheet can lead with it.
    static func linked(in text: String) -> Bool {
        text.split(whereSeparator: \.isWhitespace).contains {
            let token = $0.trimmingCharacters(in: CharacterSet(charactersIn: "().,;<>[]!?"))
            return link(String(token.prefix { $0 != "#" && $0 != "?" })) != nil
        }
    }

    func search(_ query: String) async throws -> [Page] {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, query.utf8.count <= 512
        else { throw Problem("Enter a short public search term.") }
        let text = try await call("search_openai_docs", arguments: ["query": query, "limit": 10])
        guard let body = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? Object,
            let hits = body["hits"] as? [Object], hits.count <= 10
        else { throw invalid }
        var seen = Set<URL>()
        let pages = hits.compactMap(Page.init).filter { seen.insert($0.url).inserted }
        guard hits.isEmpty || !pages.isEmpty else { throw invalid }
        return pages
    }

    /// The full page lives only in the picker. Selections always use original
    /// page indices, even when a local filter hides the surrounding excerpts.
    struct Review: Sendable {
        let excerpts: [Passage]
        private let omittedWhitespace: Bool

        init(title: String, url: URL, text: String, fetched: Date = .now) throws {
            guard Documentation.link(url.absoluteString) == url, !text.contains("\0") else {
                throw Problem.invalid
            }
            var pieces = [Passage]()
            var skipped = false
            var start = text.startIndex
            while start < text.endIndex {
                try Task.checkCancellation()
                var end = start
                var lineBreak: String.Index?
                var size = 0
                while end < text.endIndex {
                    let character = text[end]
                    size += character.unicodeScalars.count
                    if size > 8000 { break }
                    end = text.index(after: end)
                    if size >= 6000 && character.isNewline { lineBreak = end }
                }
                guard end > start else { throw Problem.invalid }
                if end < text.endIndex, let lineBreak { end = lineBreak }
                let piece = String(text[start..<end])
                if !piece.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    pieces.append(try Passage(name: title, bytes: Data(piece.utf8)))
                } else {
                    skipped = true
                }
                start = end
            }
            guard !pieces.isEmpty else { throw Problem("This documentation page has no text.") }
            let partial = pieces.count > 1 || pieces[0].text != text
            for index in pieces.indices {
                pieces[index].documentation = DocumentationSource(
                    address: url.absoluteString, fetched: fetched, partial: partial,
                    number: partial ? index + 1 : nil, count: partial ? pieces.count : nil)
            }
            excerpts = pieces
            omittedWhitespace = skipped
        }

        func attachment(_ indices: Set<Int>) throws -> Passage {
            guard let first = indices.min(), indices.allSatisfy(excerpts.indices.contains),
                let source = excerpts[first].documentation
            else { throw Problem.invalid }
            guard indices.count <= 4 else { throw Problem("Choose up to four excerpts from this page.") }
            if indices.count == 1 { return excerpts[first] }

            let ordered = indices.sorted()
            let complete = ordered.count == excerpts.count && !omittedWhitespace
            var body = ""
            for index in ordered {
                let heading = complete ? "" : (body.isEmpty ? "" : "\n\n") + "Excerpt \(index + 1)\n"
                let piece = excerpts[index].text
                guard heading.utf8.count + piece.utf8.count <= Passage.limit - body.utf8.count else {
                    throw Problem("The selected text exceeds 32 KB. Choose fewer excerpts.")
                }
                body += heading + piece
            }
            var file = try Passage(name: excerpts[first].name, bytes: Data(body.utf8))
            file.documentation = DocumentationSource(
                address: source.address, fetched: source.fetched, partial: !complete,
                count: complete ? nil : excerpts.count, numbers: complete ? nil : ordered.map { $0 + 1 })
            return file
        }

        func filtered(_ query: String) async -> [Int] {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            return excerpts.indices.filter {
                term.isEmpty || excerpts[$0].text.localizedCaseInsensitiveContains(term)
            }
        }
    }

    func fetch(_ page: Page) async throws -> Review {
        let text = try await call("fetch_openai_doc", arguments: ["url": page.url.absoluteString])
        return try Review(title: page.title, url: page.url, text: text)
    }

    private func call(_ name: String, arguments: Object) async throws -> String {
        let hello = try await rpc(
            "initialize",
            [
                "protocolVersion": version, "clientInfo": ["name": "Blot", "version": "0.1"],
                "capabilities": Object(),
            ])
        guard hello["protocolVersion"] as? String == version,
            let server = hello["serverInfo"] as? Object, server["name"] as? String == "openai-docs-mcp",
            let capabilities = hello["capabilities"] as? Object, capabilities["tools"] is Object
        else { throw invalid }
        _ = try await rpc("notifications/initialized", [:])
        var params = Object()
        var cursors = Set<String>()
        for _ in 0..<5 {
            let listing = try await rpc("tools/list", params)
            guard let tools = listing["tools"] as? [Object] else { throw invalid }
            if let tool = tools.first(where: { $0["name"] as? String == name }) {
                guard let schema = tool["inputSchema"] as? Object, schema["type"] as? String == "object",
                    let fields = schema["properties"] as? [String: Object],
                    let required = schema["required"] as? [String],
                    Set(required).isSubset(of: Set(arguments.keys)),
                    arguments.keys.allSatisfy({
                        fields[$0]?["type"] as? String == ($0 == "limit" ? "integer" : "string")
                    })
                else { throw invalid }
                let result = try await rpc("tools/call", ["name": name, "arguments": arguments])
                guard result["isError"] == nil || result["isError"] as? Bool == false,
                    let content = result["content"] as? [Object], content.count == 1,
                    content[0]["type"] as? String == "text", let text = content[0]["text"] as? String
                else { throw invalid }
                return text
            }
            guard let next = listing["nextCursor"] as? String, !next.isEmpty, next.utf8.count <= 4096,
                cursors.insert(next).inserted
            else { throw invalid }
            params = ["cursor": next]
        }
        throw invalid
    }

    private func rpc(_ method: String, _ params: Object) async throws -> Object {
        try Task.checkCancellation()
        let notification = method == "notifications/initialized"
        let id = UUID().uuidString
        var message: Object = ["jsonrpc": "2.0", "method": method, "params": params]
        if !notification { message["id"] = id }
        var request = URLRequest(url: endpoint, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        if method != "initialize" { request.setValue(version, forHTTPHeaderField: "MCP-Protocol-Version") }
        request.httpBody = try JSONSerialization.data(withJSONObject: message)
        let (data, response) = try await read(request)
        try Task.checkCancellation()
        guard data.count <= Self.maximum else { throw Self.oversized }
        guard let http = response as? HTTPURLResponse, http.url == endpoint,
            http.value(forHTTPHeaderField: "Mcp-Session-Id") == nil
        else { throw invalid }
        if notification {
            guard http.statusCode == 202, data.isEmpty else { throw invalid }
            return [:]
        }
        guard http.statusCode == 200 else {
            throw Problem("OpenAI Docs couldn’t complete this read. Try again later.")
        }
        let payload: Data
        switch http.mimeType {
        case "application/json": payload = data
        case "text/event-stream":
            guard let events = String(data: data, encoding: .utf8) else { throw invalid }
            let messages = events.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
                .map { part in
                    part.split(separator: "\n").filter { $0.hasPrefix("data:") }.map { $0.dropFirst(5) }
                        .joined(separator: "\n")
                }
                .filter { !$0.isEmpty }
            guard messages.count == 1 else { throw invalid }
            payload = Data(messages[0].utf8)
        default: throw invalid
        }
        guard let reply = try JSONSerialization.jsonObject(with: payload) as? Object,
            reply["jsonrpc"] as? String == "2.0", reply["id"] as? String == id,
            reply["error"] == nil, reply["method"] == nil, let result = reply["result"] as? Object
        else { throw invalid }
        return result
    }
}

struct DocumentationSource: Codable, Equatable {
    let address: String
    let fetched: Date
    let partial: Bool
    var number: Int?
    var count: Int?
    var numbers: [Int]?
    var scope: String {
        if !partial { return "Page text" }
        if let numbers, let count, count > 1, (2...4).contains(numbers.count),
            numbers.allSatisfy({ (1...count).contains($0) })
        {
            return "Excerpts " + numbers.map(String.init).joined(separator: ", ") + " of " + String(count)
        }
        guard let number, let count, count > 1, (1...count).contains(number) else { return "Partial excerpt" }
        return "Excerpt \(number) of \(count)"
    }
    var link: URL? { Documentation.link(address) }
}

/// A channel grants one daily read of a public page. Compare only the
/// numbered excerpt the person saw. A shift in pagination can change it.
struct DocsWatch: Codable, Equatable, Identifiable {
    let id: UUID
    let channel: UUID
    let owner: UUID?
    var baseline: Passage
    var attempted: Date
    var outcome: Outcome
    var onAppReturn: Bool?

    enum Outcome: Codable, Equatable {
        case saved, matched, failed, missing
        case changed(Passage)
    }

    init?(_ file: Passage, channel: UUID, owner: UUID?, now: Date) {
        guard let source = file.documentation, source.link != nil, source.numbers == nil,
            !source.partial || (source.number ?? 0) > 0
        else { return nil }
        self.id = UUID()
        self.channel = channel
        self.owner = owner
        baseline = file
        attempted = now
        outcome = .saved
    }

    var next: Date { attempted.addingTimeInterval(86400) }
    var pending: Passage? {
        if case .changed(let file) = outcome { return file }
        return nil
    }
    var notice: String? {
        switch outcome {
        case .saved, .matched: return nil
        case .failed: return "Couldn’t check OpenAI Docs"
        case .missing: return "OpenAI Docs excerpt unavailable"
        case .changed: return "OpenAI Docs text changed"
        }
    }

    func compare(_ review: Documentation.Review) throws -> Outcome {
        guard let source = baseline.documentation, let link = source.link,
            review.excerpts.first?.documentation?.link == link
        else { throw Problem.invalid }
        let number = source.number ?? 1
        guard number > 0, number <= review.excerpts.count else { return .missing }
        let incoming = review.excerpts[number - 1]
        return incoming.text == baseline.text && incoming.documentation?.partial == source.partial
            ? .matched : .changed(incoming)
    }
}

extension Documentation {
    func refresh(_ file: Passage) async throws -> Review {
        guard let url = file.documentation?.link else { throw Problem.invalid }
        let text = try await call("fetch_openai_doc", arguments: ["url": url.absoluteString])
        return try Review(title: file.name, url: url, text: text)
    }
}

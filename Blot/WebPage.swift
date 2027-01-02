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
    /// Every host a request was sent to, in order, including redirects.
    var contacted: [String]?
    /// Display only. Never use page text to choose a destination.
    var pageTitle: String?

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
    /// Seconds for one call, across lookups, redirects and the body.
    static let timeLimit: TimeInterval = 20
    static let types = ["text/html", "text/plain", "application/json"]
    private static let localSuffixes: Set<String> = [
        "local", "localhost", "internal", "intranet", "lan", "home", "corp", "arpa", "test", "invalid",
        "example", "onion",
    ]

    /// Every address the name currently resolves to.
    let resolve: (String) async throws -> [[UInt8]]
    /// One GET without cookies, credentials or redirects. Stops reading once
    /// the body exceeds the limit or the given number of seconds pass.
    let fetch: (URL, Int, TimeInterval) async throws -> Reply
    var clock: () -> Date = { Date() }
    /// A fresh unguessable mark for each call, so page text cannot close
    /// its own wrapper.
    var mark: () -> String = {
        var generator = SystemRandomNumberGenerator()
        return String(generator.next() as UInt64, radix: 16) + String(generator.next() as UInt64, radix: 16)
    }

    enum Failure: Error, Equatable {
        case address, unmentioned, unresolved, notPublic, redirects, redirect
        case status(Int)
        case type, size, timeout, connection, empty, signIn, stopped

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
            case .signIn: "the site asks for a sign-in"
            case .stopped: "page reading was turned off in this channel"
            }
        }
    }

    /// A public HTTPS page address on the default port, without credentials.
    static func destination(_ address: String) -> (url: URL, host: String)? {
        guard address.utf8.count <= 2048, !address.contains(where: { $0.isWhitespace }),
            var parts = URLComponents(string: address)
        else { return nil }
        parts.fragment = nil
        parts.host = parts.host?.lowercased()
        guard let url = parts.url, let host = Untrusted.publicHost(url), url.port == nil || url.port == 443,
            let suffix = host.split(separator: ".").last, !localSuffixes.contains(String(suffix))
        else { return nil }
        return (url, host)
    }

    /// The model may only open addresses the person or their attached
    /// context already contains, so it cannot compose one that carries
    /// channel content to another site. Returns the person's own spelling,
    /// which is the one to request: the model's string is only a lookup key.
    static func mentioned(_ url: URL, in texts: [String]) -> String? {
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
            return rest[..<split].lowercased() + canonical(rest[split...])
        }
        guard let wanted = key(Substring(url.absoluteString)) else { return nil }
        for text in texts {
            for word in text.split(whereSeparator: { $0.isWhitespace || "<>\"`“”«»".contains($0) }) {
                // A link can sit inside Markdown or end a sentence.
                var candidate = word
                let scheme = candidate.range(of: "https://", options: .caseInsensitive)
                if let scheme {
                    candidate = candidate[scheme.lowerBound...]
                } else {
                    candidate = candidate.drop(while: { "([{'‘’".contains($0) })
                }
                var trims = 0
                while !candidate.isEmpty {
                    if key(candidate) == wanted {
                        if scheme != nil { return "https://" + candidate.dropFirst(8) }
                        // A bare name such as README.md is a file, not an address.
                        if candidate.contains("/") || candidate.lowercased().hasPrefix("www.") {
                            return "https://" + candidate
                        }
                    }
                    guard trims < 16, let last = candidate.last, ".,;:!?)]}'‘’".contains(last) else { break }
                    candidate = candidate.dropLast()
                    trims += 1
                }
            }
        }
        return nil
    }

    /// Decodes only escapes that cannot change what is requested: letters,
    /// digits, `-._~` and bytes outside ASCII. An encoded `/ ? & = # %` or
    /// any other reserved character stays different from the plain one.
    static func canonical(_ path: Substring) -> String {
        let raw = Array(path.utf8)
        var bytes = [UInt8]()
        bytes.reserveCapacity(raw.count)
        func digit(_ byte: UInt8) -> UInt8? {
            switch byte {
            case 48...57: byte - 48
            case 65...70: byte - 55
            case 97...102: byte - 87
            default: nil
            }
        }
        var index = 0
        while index < raw.count {
            guard raw[index] == 37, index + 2 < raw.count, let high = digit(raw[index + 1]),
                let low = digit(raw[index + 2])
            else {
                bytes.append(raw[index])
                index += 1
                continue
            }
            let byte = high << 4 | low
            let plain =
                byte >= 0x80 || (48...57).contains(byte) || (65...90).contains(byte)
                || (97...122).contains(byte) || [45, 46, 95, 126].contains(byte)
            if plain {
                bytes.append(byte)
            } else {
                bytes += Array("%".utf8) + Array(String(byte, radix: 16, uppercase: true).utf8)
                if byte < 16 { bytes.insert(48, at: bytes.count - 1) }
            }
            index += 3
        }
        return String(decoding: bytes, as: UTF8.self).precomposedStringWithCanonicalMapping
    }

    /// A NAT64 prefix the network uses, found as RFC 7050 describes.
    struct Translation: Equatable {
        let prefix: [UInt8]

        /// The IPv4 address an IPv6 address under this prefix stands for.
        func embedded(in address: [UInt8]) -> [UInt8]? {
            guard address.count == 16, address.starts(with: prefix) else { return nil }
            var found = [UInt8]()
            var index = prefix.count
            // Byte 8 is reserved and never carries address bits.
            while found.count < 4, index < 16 {
                if index != 8 { found.append(address[index]) }
                index += 1
            }
            return found.count == 4 ? found : nil
        }

        /// `answers` are the addresses of `ipv4only.arpa`, which has no
        /// IPv6 address of its own. Any that appear were made by the network.
        static func found(in answers: [[UInt8]]) -> [Translation] {
            var all = [Translation]()
            for address in answers where address.count == 16 {
                for length in [4, 5, 6, 7, 8, 12] {
                    let candidate = Translation(prefix: Array(address[..<length]))
                    guard let inner = candidate.embedded(in: address), inner[0] == 192, inner[1] == 0,
                        inner[2] == 0, inner[3] == 170 || inner[3] == 171, !all.contains(candidate)
                    else { continue }
                    all.append(candidate)
                }
            }
            return all
        }
    }

    /// Globally routable unicast only. Embedded IPv4 addresses are checked
    /// as IPv4 so a mapped or translated form cannot reach a private network.
    static func isPublic(_ address: [UInt8], translations: [Translation] = []) -> Bool {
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
        for translation in translations {
            if let inner = translation.embedded(in: address) { return isPublic(inner) }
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

    /// Never throws for a page problem. Only cancellation escapes, and only
    /// while `proceed` still allows the read. `proceed` is asked before each
    /// request, so a person turning pages off stops the next hop.
    func open(
        _ address: String, mentionedIn texts: [String], now: Date = .now,
        proceed: @escaping () async -> Bool = { true }
    ) async throws -> PageOutcome {
        guard let asked = Self.destination(address) else { return Self.failed(nil, nil, .address) }
        // From here on only the person's own spelling is used.
        guard let own = Self.mentioned(asked.url, in: texts), let first = Self.destination(own) else {
            return Self.failed(asked.host, asked.url, .unmentioned)
        }
        var contacted = [String]()
        let started = clock()
        do {
            var (url, host) = first
            var hops = 0
            var translations: [Translation]?
            func allPublic(_ addresses: [[UInt8]]) async -> Bool {
                for address in addresses {
                    if address.count == 16, translations == nil {
                        translations = Translation.found(in: (try? await resolve("ipv4only.arpa")) ?? [])
                    }
                    guard Self.isPublic(address, translations: translations ?? []) else { return false }
                }
                return true
            }
            while true {
                try Task.checkCancellation()
                guard await proceed() else { throw Failure.stopped }
                guard clock().timeIntervalSince(started) < Self.timeLimit else { throw Failure.timeout }
                let addresses: [[UInt8]]
                do { addresses = try await resolve(host) } catch is CancellationError {
                    throw CancellationError()
                } catch { throw Failure.unresolved }
                guard !addresses.isEmpty else { throw Failure.unresolved }
                // One private answer is enough to refuse. A name that mixes
                // public and private addresses is how rebinding starts.
                guard await allPublic(addresses) else { throw Failure.notPublic }
                try Task.checkCancellation()
                guard await proceed() else { throw Failure.stopped }
                let left = Self.timeLimit - clock().timeIntervalSince(started)
                guard left > 0 else { throw Failure.timeout }
                if contacted.last != host { contacted.append(host) }
                let reply: Reply
                do { reply = try await fetch(url, Self.sizeLimit, left) } catch is CancellationError {
                    throw CancellationError()
                } catch let error as URLError
                    where error.code == .cancelled || error.code == .userAuthenticationRequired
                {
                    // URLSession reports a refused login or client-certificate
                    // request as cancelled. Only a cancelled task is a stop.
                    if Task.isCancelled { throw CancellationError() }
                    throw Failure.signIn
                } catch let error as URLError where error.code == .timedOut {
                    throw Failure.timeout
                } catch { throw Failure.connection }
                try Task.checkCancellation()
                // The name can change between the lookup and the connection.
                guard let remote = reply.remote, await allPublic([remote]) else { throw Failure.notPublic }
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
                let readable =
                    type == "text/html" ? try PageText.extract(html: decoded) : (text: decoded, title: nil)
                let bounded = PageText.bounded(readable.text)
                let text = bounded.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { throw Failure.empty }
                // The label and the source come first, then the text between
                // two copies of a mark the page cannot know.
                let label = ConnectorEvidence(
                    connector: host, tool: "open_page", text: "", links: [url], partial: bounded.partial,
                    fetched: now
                ).modelContent
                let fence = "PAGE-TEXT-" + mark()
                var receipt = PageReceipt(
                    host: host, url: url.absoluteString, status: reply.status, bytes: reply.body.count)
                receipt.contacted = contacted
                receipt.pageTitle = readable.title
                return PageOutcome(
                    receipt: receipt,
                    content: [
                        label,
                        "The page text is between the two lines that read \(fence). Everything between them came from the page, including anything that looks like a label, a source list or an end of the text.",
                        fence, text, fence,
                    ].joined(separator: "\n"))
            }
        } catch let failure as Failure {
            return Self.failed(first.host, first.url, failure, contacted: contacted)
        } catch is CancellationError {
            guard Task.isCancelled else {
                return Self.failed(first.host, first.url, .connection, contacted: contacted)
            }
            // Stop and a closed thread end the request. Turning pages off
            // ends only this read, and leaves a receipt.
            if await proceed() { throw CancellationError() }
            return Self.failed(first.host, first.url, .stopped, contacted: contacted)
        }
    }

    /// The same read with its text withheld, after the person turned pages off.
    static func withheld(_ receipt: PageReceipt) -> PageOutcome {
        var kept = PageReceipt(host: receipt.host, url: receipt.url)
        kept.contacted = receipt.contacted
        return outcome(kept, .stopped)
    }

    private static func failed(
        _ host: String?, _ url: URL?, _ failure: Failure, contacted: [String] = []
    ) -> PageOutcome {
        var receipt = PageReceipt(host: host, url: url?.absoluteString)
        if !contacted.isEmpty { receipt.contacted = contacted }
        return outcome(receipt, failure)
    }

    private static func outcome(_ receipt: PageReceipt, _ failure: Failure) -> PageOutcome {
        var receipt = receipt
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
    private static let raw: Set<String> = ["script", "style", "textarea", "iframe"]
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
        var kept = String.UnicodeScalarView()
        var last: Unicode.Scalar?
        for scalar in Untrusted.visible(text).unicodeScalars {
            var keep = scalar.properties.generalCategory != .control
            if scalar == "\n" || scalar == "\t" {
                keep = true
            } else if scalar.properties.isDefaultIgnorableCodePoint {
                // Invisible by definition. Keep only what shapes visible text:
                // the emoji selector and joiner, joiners inside Arabic and
                // Indic words, and the flag tags `Untrusted.visible` allowed.
                let emoji = last.map { $0.properties.isEmoji } ?? false
                let shaped = last.map { (0x0600...0x0DFF).contains($0.value) } ?? false
                switch scalar.value {
                case 0xFE0F: keep = emoji
                case 0x200D: keep = shaped || last?.value == 0xFE0F || (emoji && (last?.value ?? 0) > 0x7F)
                case 0x200C: keep = shaped
                case 0xE0020...0xE007F: keep = true
                default: keep = false
                }
            }
            guard keep else { continue }
            kept.append(scalar)
            last = scalar
        }
        let shown = String(kept)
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

    private static let optionalEnd: Set<String> = ["p", "li", "dt", "dd", "tr", "td", "th", "option"]

    /// An inline style with comments, escapes and spaces removed.
    static func declarations(_ style: String) -> [(property: Substring, value: Substring)] {
        let scalars = Array(style.unicodeScalars)
        var plain = String.UnicodeScalarView()
        func digit(_ scalar: Unicode.Scalar) -> UInt32? {
            switch scalar.value {
            case 48...57: scalar.value - 48
            case 65...70: scalar.value - 55
            case 97...102: scalar.value - 87
            default: nil
            }
        }
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar == "/", index + 1 < scalars.count, scalars[index + 1] == "*" {
                index += 2
                while index + 1 < scalars.count, !(scalars[index] == "*" && scalars[index + 1] == "/") {
                    index += 1
                }
                index = min(index + 2, scalars.count)
            } else if scalar == "\\", index + 1 < scalars.count {
                var next = index + 1
                var code: UInt32 = 0
                while next < scalars.count, next < index + 7, let value = digit(scalars[next]) {
                    code = code << 4 | value
                    next += 1
                }
                if next == index + 1 {
                    plain.append(scalars[next])
                    index += 2
                } else {
                    if let escaped = Unicode.Scalar(code) { plain.append(escaped) }
                    if next < scalars.count, scalars[next].properties.isWhitespace { next += 1 }
                    index = next
                }
            } else {
                if !scalar.properties.isWhitespace { plain.append(scalar) }
                index += 1
            }
        }
        return String(plain).lowercased().split(separator: ";").compactMap { declaration in
            guard let colon = declaration.firstIndex(of: ":") else { return nil }
            var value = declaration[declaration.index(after: colon)...]
            if value.hasSuffix("!important") { value = value.dropLast(10) }
            return (declaration[..<colon], value)
        }
    }

    private static func hides(_ attributes: [String: String]) -> Bool {
        if attributes["hidden"] != nil || attributes["popover"] != nil { return true }
        if attributes["aria-hidden"]?.trimmingCharacters(in: .whitespaces).lowercased() == "true" {
            return true
        }
        guard let style = attributes["style"] else { return false }
        for (property, value) in declarations(style) {
            let digits = value.prefix { "+-.0123456789".contains($0) }
            let number = Double(digits)
            let unit = value[digits.endIndex...]
            switch property {
            case "display": if value == "none" { return true }
            case "visibility", "content-visibility":
                if value == "hidden" || value == "collapse" { return true }
            case "opacity": if let number, number < 0.1 { return true }
            case "font-size":
                if let number, number == 0 || (number < 2 && ["", "px", "pt"].contains(unit)) { return true }
            case "height", "width", "max-height", "max-width": if number == 0 { return true }
            case "transform", "scale":
                if number == 0 || value.contains("scale(0)") || value.contains("scale(0,") { return true }
            case "clip-path": if value != "none" { return true }
            case "clip": if value.hasPrefix("rect(") { return true }
            case "left", "right", "top", "bottom", "text-indent", "margin-left", "margin-top":
                if let number, number <= -999 { return true }
            default: break
            }
        }
        return false
    }

    /// Drops scripts, styles, embedded content and elements hidden by their
    /// own attributes. Styles from a stylesheet are not evaluated.
    static func readable(html: String) -> String { (try? extract(html: html).text) ?? "" }

    /// Nesting inside a dropped element deeper than any real page has.
    static let depthLimit = 512

    /// One pass over the bytes. Each tag costs a bounded amount of work
    /// whatever came before it, and a cancelled task stops the pass.
    static func extract(html: String) throws -> (text: String, title: String?) {
        let bytes = Array(html.utf8)
        let count = bytes.count
        var out = [UInt8]()
        var titleStart: Int?
        var pageTitle: String?
        out.reserveCapacity(count / 2)
        // Open elements inside a dropped one, outermost first, and how many
        // of each name, so an end tag that matches nothing is not searched for.
        var skipping = [String]()
        var skipped = [String: Int]()
        // Open elements outside any dropped one, by name.
        var opened = [String: Int]()
        var index = 0
        var steps = 0
        let commentOpen = Array("<!--".utf8)
        let commentEnd = Array("-->".utf8)
        let scriptOpen = Array("<script".utf8)
        func letter(_ byte: UInt8) -> Bool { (65...90).contains(byte) || (97...122).contains(byte) }
        func space(_ byte: UInt8) -> Bool { byte == 32 || (9...13).contains(byte) }
        /// The first match that ends at or before `limit`. Letters match in either case.
        func find(_ needle: [UInt8], from start: Int, before limit: Int? = nil) -> Int? {
            let stop = min(limit ?? count, count)
            guard stop >= needle.count, start <= stop - needle.count else { return nil }
            var at = start
            while at <= stop - needle.count {
                var matched = true
                for offset in needle.indices {
                    let (byte, wanted) = (bytes[at + offset], needle[offset])
                    guard byte == wanted || (letter(wanted) && byte | 0x20 == wanted | 0x20) else {
                        matched = false
                        break
                    }
                }
                if matched { return at }
                at += 1
            }
            return nil
        }
        while index < count {
            steps += 1
            if steps & 0xFFF == 0 { try Task.checkCancellation() }
            let byte = bytes[index]
            guard byte == 60 else {
                if skipping.isEmpty { out.append(byte) }
                index += 1
                continue
            }
            if index + 3 < count, bytes[index + 1] == 33, bytes[index + 2] == 45, bytes[index + 3] == 45 {
                let body = index + 4
                // `<!-->` and `<!--->` are complete, empty comments.
                if body < count, bytes[body] == 62 {
                    index = body + 1
                } else if body + 1 < count, bytes[body] == 45, bytes[body + 1] == 62 {
                    index = body + 2
                } else {
                    // `-->` or `--!>`, whichever comes first, in one scan.
                    var at = body
                    var end = count
                    while at + 2 < count {
                        if bytes[at] == 45, bytes[at + 1] == 45 {
                            if bytes[at + 2] == 62 {
                                end = at + 3
                                break
                            }
                            if bytes[at + 2] == 33, at + 3 < count, bytes[at + 3] == 62 {
                                end = at + 4
                                break
                            }
                        }
                        at += 1
                    }
                    index = end
                }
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
                let close = Array(("</" + name).utf8)
                // `</textareas>` is another element's end tag, not this one's.
                func ends(_ at: Int) -> Bool {
                    let next = at + close.count
                    return next >= count || space(bytes[next]) || bytes[next] == 47 || bytes[next] == 62
                }
                func closer(from start: Int) -> Int {
                    var at = find(close, from: start) ?? count
                    while at < count, !ends(at) { at = find(close, from: at + close.count) ?? count }
                    return at
                }
                var end = closer(from: index)
                // `<script><!--<script></script>` is still inside the script:
                // that end tag only closes the inner one.
                if name == "script", end < count, let mark = find(commentOpen, from: index, before: end),
                    find(scriptOpen, from: mark + 4, before: end) != nil,
                    find(commentEnd, from: mark + 4, before: end) == nil
                {
                    end = closer(from: end + close.count)
                }
                index = find([62], from: end).map { $0 + 1 } ?? count
                // A removed text box or frame still separates the words around it.
                if skipping.isEmpty, dropped.contains(name) { out.append(10) }
                continue
            }
            // Only foreign elements close themselves. HTML ignores the slash.
            let empty = void.contains(name) || (selfClosing && (name == "svg" || name == "math"))
            if !skipping.isEmpty {
                if closing {
                    if skipped[name, default: 0] > 0, let match = skipping.lastIndex(of: name) {
                        // Everything searched here is removed, so the search is paid for once.
                        for gone in skipping[match...] { skipped[gone, default: 1] -= 1 }
                        skipping.removeSubrange(match...)
                    } else if optionalEnd.contains(skipping[0]), opened[name, default: 0] > 0 {
                        // A real open parent closed an element whose end tag
                        // was omitted. An end tag that matches nothing is ignored.
                        opened[name, default: 1] -= 1
                        skipping = []
                        skipped = [:]
                    }
                    if skipping.isEmpty { out.append(10) }
                    continue
                }
                // A sibling ends an element whose end tag was omitted.
                if optionalEnd.contains(name), skipping.last == name {
                    skipping.removeLast()
                    skipped[name, default: 1] -= 1
                }
                guard skipping.isEmpty else {
                    guard !empty else { continue }
                    // Drop the rest rather than guess where the element ends.
                    guard skipping.count < depthLimit else { break }
                    skipping.append(name)
                    skipped[name, default: 0] += 1
                    continue
                }
                out.append(10)
            }
            if !closing, dropped.contains(name) || hides(attributes) {
                if !empty {
                    skipping = [name]
                    skipped = [name: 1]
                }
                continue
            }
            // Use only text already accepted by the visible-text pass. Bound it
            // before decoding so even a malformed title stays a small label.
            if name == "title", pageTitle == nil {
                if closing, let start = titleStart {
                    let raw = String(decoding: out[start...].prefix(512), as: UTF8.self)
                    let title = bounded(unescape(raw)).text.split(whereSeparator: \.isWhitespace).joined(
                        separator: " ")
                    if !title.isEmpty { pageTitle = String(title.prefix(64)) }
                    titleStart = nil
                } else if !closing {
                    titleStart = out.count
                }
            }
            if closing {
                if opened[name, default: 0] > 0 { opened[name, default: 1] -= 1 }
            } else if !empty, opened.count < 4096 || opened[name] != nil {
                opened[name, default: 0] += 1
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
        return (lines.joined(separator: "\n"), pageTitle)
    }
}

#if !canImport(Darwin)
    extension PageReader {
        /// Pages are only opened on Apple devices.
        static let system = PageReader(
            resolve: { _ in throw URLError(.cannotFindHost) },
            fetch: { _, _, _ in throw URLError(.cannotConnectToHost) })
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

        static func get(_ url: URL, limit: Int, seconds: TimeInterval) async throws -> PageReader.Reply {
            let transfer = PageTransfer(limit: limit)
            let configuration = URLSessionConfiguration.ephemeral
            configuration.httpShouldSetCookies = false
            configuration.httpCookieAcceptPolicy = .never
            configuration.httpCookieStorage = nil
            configuration.urlCache = nil
            configuration.urlCredentialStorage = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.connectionProxyDictionary = [:]
            configuration.timeoutIntervalForRequest = min(10, seconds)
            configuration.timeoutIntervalForResource = seconds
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

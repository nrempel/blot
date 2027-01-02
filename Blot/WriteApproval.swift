import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// One consequential action outside Blot, reviewed inline before anything is sent.
/// The record is generic. An adapter names the fields, validates them and talks to the service.
struct WriteProposal: Codable, Identifiable, Equatable {
    var attentionTitle: String {
        if phase == .unconfirmed { return "Check an unconfirmed action" }
        #if DEBUG
            if adapter == TourCalendarEvent().id, let title = content["title"],
                let calendar = target["calendar"], let when = target["when"]
            {
                return "Add “\(title)” to the \(calendar) calendar for \(when)?"
            }
        #endif
        return "Review an action"
    }

    enum Phase: String, Codable {
        /// Waiting for a decision. Dismissing a review leaves it here.
        case pending
        /// Approved once for one exact revision. Nothing has left the phone.
        case approved
        /// The request was handed to the network. Only a confirmed answer leaves this state.
        case sending
        /// The service may or may not have acted. Look for the result. Never send again.
        case unconfirmed
        case completed
        case declined
        /// Confirmed that nothing was created. A new attempt needs a new review.
        case notSent
        /// The request changed or access went away before a decision.
        case withdrawn
    }

    struct Identity: Codable, Equatable {
        /// Blot's local account record. Never a provider token or numeric ID.
        let account: UUID
        let provider: String
        let login: String
    }

    /// The exact version a person approved. Execution uses only this copy.
    struct Sealed: Codable, Equatable {
        let revision: UUID
        let operation: UUID
        let adapter: String
        let identity: Identity
        let target: [String: String]
        let content: [String: String]
        let approved: Date
    }

    struct Receipt: Codable, Equatable {
        let url: URL
        let confirmed: Date
    }

    var id = UUID()
    let channel: UUID
    /// The request that explicitly asked for this action. An investigation never creates one.
    var origin: UUID?
    let adapter: String
    let identity: Identity
    /// Where the action lands. Fixed after creation. A different destination is a different proposal.
    let target: [String: String]
    var content: [String: String]
    /// Supporting material shown with the decision, such as a diff summary. Never sent.
    var preview: String?
    var revision = UUID()
    var phase = Phase.pending
    var sealed: Sealed?
    var dispatched: Date?
    /// The service's own clock, read while access was checked just before sending.
    var placed: Date?
    var receipt: Receipt?
    /// What a read-only check last saw of work that continues after the request. See CodingHandoff.swift.
    var progress: WriteProgress?
    var note: String?
    /// Where a person can look when Blot cannot tell whether a request landed. Never a receipt.
    var lookup: URL?
    var created = Date()
    var updated = Date()

    var needsDecision: Bool { phase == .pending || phase == .unconfirmed }

    /// Editing replaces the revision, so an approval for the earlier text cannot apply.
    @discardableResult
    mutating func edit(_ changes: [String: String], now: Date = .now) -> Bool {
        guard phase == .pending, changes != content else { return false }
        content = changes
        revision = UUID()
        note = nil
        updated = now
        return true
    }

    /// Single use. A second tap, or a tap on an older revision, finds nothing to approve.
    mutating func approve(_ reviewed: UUID, now: Date = .now) -> Sealed? {
        guard phase == .pending, reviewed == revision else { return nil }
        let seal = Sealed(
            revision: revision, operation: UUID(), adapter: adapter, identity: identity, target: target,
            content: content, approved: now)
        sealed = seal
        phase = .approved
        note = nil
        updated = now
        return seal
    }

    @discardableResult
    mutating func decline(now: Date = .now) -> Bool {
        guard phase == .pending || phase == .notSent else { return false }
        phase = .declined
        sealed = nil
        note = nil
        updated = now
        return true
    }

    /// A request that may already have reached the service cannot be withdrawn.
    @discardableResult
    mutating func withdraw(_ reason: String, now: Date = .now) -> Bool {
        guard phase == .pending || phase == .approved else { return false }
        phase = .withdrawn
        sealed = nil
        note = reason
        updated = now
        return true
    }

    /// Record the hand-off before the request starts so a relaunch can tell the difference.
    mutating func beginSending(_ operation: UUID, now: Date = .now) -> Sealed? {
        guard phase == .approved, let sealed, sealed.operation == operation, sealed.revision == revision,
            sealed.content == content, sealed.target == target, sealed.identity == identity
        else { return nil }
        phase = .sending
        dispatched = now
        updated = now
        return sealed
    }

    /// Step back from an approval that never reached the network.
    mutating func release(_ operation: UUID, note reason: String, to next: Phase, now: Date = .now) {
        guard phase == .approved, sealed?.operation == operation, next == .pending || next == .notSent
        else { return }
        phase = next
        sealed = nil
        revision = UUID()
        note = reason
        updated = now
    }

    mutating func settle(_ operation: UUID, _ outcome: WriteOutcome, now: Date = .now) {
        guard phase == .sending || phase == .unconfirmed, sealed?.operation == operation else { return }
        switch outcome {
        case .confirmed(let url):
            phase = .completed
            receipt = Receipt(url: url, confirmed: now)
            note = nil
            lookup = nil
        case .refused(let reason):
            phase = .notSent
            note = reason
            lookup = nil
        case .unknown(let reason):
            phase = .unconfirmed
            note = reason
        }
        updated = now
    }

    /// A person asks for another review after a confirmed non-delivery.
    @discardableResult
    mutating func reviewAgain(now: Date = .now) -> Bool {
        guard phase == .notSent else { return false }
        phase = .pending
        sealed = nil
        dispatched = nil
        placed = nil
        revision = UUID()
        note = nil
        updated = now
        return true
    }

    /// After a relaunch no request is in flight on this phone. An approval that was never
    /// handed over needs a fresh decision. A hand-off without an answer is unknown.
    mutating func recover(now: Date = .now) {
        switch phase {
        case .approved:
            phase = .pending
            sealed = nil
            revision = UUID()
            note = "Blot closed before sending. Nothing was sent. Review it again."
            updated = now
        case .sending:
            phase = .unconfirmed
            note = "Blot closed while sending. It may have gone through."
            updated = now
        default: break
        }
    }
}

enum WriteOutcome: Equatable {
    case confirmed(URL)
    /// The service answered and did not act.
    case refused(String)
    /// No trustworthy answer. Reconcile before anything else.
    case unknown(String)
}

/// Never Codable and never printed. A write credential stays out of workspaces, logs and fixtures.
struct WriteSecret: CustomStringConvertible, CustomDebugStringConvertible {
    fileprivate let value: String
    init(_ value: String) { self.value = value }
    var description: String { "redacted" }
    var debugDescription: String { "redacted" }
}

/// Permission to act, issued for one account immediately before one request.
/// A read connection cannot produce one.
struct WriteLease {
    let identity: WriteProposal.Identity
    /// Destinations this grant may change, in the adapter's own terms.
    let destinations: Set<String>
    let secret: WriteSecret
    /// The service's clock when this lease was checked, when the authorizer saw it.
    var clock: Date?

    func covers(_ identity: WriteProposal.Identity, destination: String) -> Bool {
        self.identity.account == identity.account && self.identity.provider == identity.provider
            && self.identity.login.caseInsensitiveCompare(identity.login) == .orderedSame
            && destinations.contains { $0.caseInsensitiveCompare(destination) == .orderedSame }
    }
}

/// A separately authorized, write-capable connection. No build provides one yet.
@MainActor protocol WriteAuthorizer: AnyObject {
    /// Ask again for every request. Return nil when access is missing, revoked or for another account.
    func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease?
}

protocol WriteTransport {
    /// Must not follow redirects or retry.
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

struct WriteField: Equatable, Identifiable {
    let key: String
    let label: String
    var multiline = false
    var id: String { key }
}

enum WriteSearch: Equatable {
    case found(URL)
    /// Nothing matches. Not proof that nothing was created, so never a reason to send again.
    case absent
    /// Reads cannot settle it: no single result matches. Never a reason to send again.
    case unclear(String, URL)
}

protocol WriteAdapter {
    var id: String { get }
    /// The decision in plain words, such as “Open a pull request”.
    var title: String { get }
    /// A specific button label, such as “Open PR”.
    var action: String { get }
    /// What the receipt calls the result, such as “Pull request opened”.
    var done: String { get }
    var targetFields: [WriteField] { get }
    var contentFields: [WriteField] { get }
    func validate(target: [String: String], content: [String: String]) throws
    /// The unit a lease must cover, such as owner/repository.
    func destination(_ target: [String: String]) -> String
    /// One sentence on what other people will see.
    func effect(target: [String: String], identity: WriteProposal.Identity) -> String
    func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest
    func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome
    /// Look for the result of an earlier request using reads only.
    func find(
        _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease, transport: WriteTransport
    ) async throws -> WriteSearch
}

/// When an unconfirmed request was sent. The phone's clock is never compared with the service's.
struct WriteAttempt {
    /// The service's clock just before sending. Preferred: no phone clock is involved.
    let placed: Date?
    /// The phone's clock at sending and at the check. Only used without `placed`, and only as a
    /// stopwatch that can shorten the search, never lengthen it past the moment of sending.
    let sent: Date
    let now: Date
}

struct WriteProblem: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Every new capability is off until its authorization is proven.
/// Writing needs both a known adapter and a write-capable connection.
@MainActor final class WriteCapability {
    let authorizer: WriteAuthorizer
    let transport: WriteTransport
    let adapters: [String: WriteAdapter]
    /// Whether the proposal's channel still publishes where the proposal points.
    /// Asked at approval, besides the authorizer. Nil allows every channel.
    var permits: ((Workspace, WriteProposal) -> Bool)?

    init(authorizer: WriteAuthorizer, transport: WriteTransport, adapters: [WriteAdapter] = GitHubWrite.all) {
        self.authorizer = authorizer
        self.transport = transport
        self.adapters = Dictionary(uniqueKeysWithValues: adapters.map { ($0.id, $0) })
    }
}

/// Drives one proposal from a decision to a confirmed result.
/// All state lives in the workspace so a relaunch sees exactly what happened.
@MainActor final class WriteDesk {
    let capability: WriteCapability?
    let read: () -> Workspace
    let change: (UUID, (inout WriteProposal) -> Void) -> Void
    /// Returns false when the change is not on disk.
    let persist: () -> Bool
    var busy = Set<UUID>()
    var now: () -> Date = { .now }

    init(
        capability: WriteCapability?, read: @escaping () -> Workspace,
        change: @escaping (UUID, (inout WriteProposal) -> Void) -> Void, persist: @escaping () -> Bool
    ) {
        self.capability = capability
        self.read = read
        self.change = change
        self.persist = persist
    }

    var available: Bool { capability != nil }

    func proposal(_ id: UUID) -> WriteProposal? { read().write(id) }

    func adapter(for proposal: WriteProposal) -> WriteAdapter? {
        (capability?.adapters ?? GitHubWrite.registry)[proposal.adapter]
    }

    func edit(_ id: UUID, content: [String: String]) throws {
        guard let proposal = proposal(id), let adapter = adapter(for: proposal) else { return }
        try adapter.validate(target: proposal.target, content: content)
        change(id) { $0.edit(content, now: self.now()) }
        _ = persist()
    }

    func decline(_ id: UUID) {
        change(id) { $0.decline(now: self.now()) }
        _ = persist()
    }

    func reviewAgain(_ id: UUID) {
        change(id) { $0.reviewAgain(now: self.now()) }
        _ = persist()
    }

    /// Approve the revision on screen and carry it out once.
    func approve(_ id: UUID, revision: UUID) async {
        guard let capability, !busy.contains(id), let current = proposal(id),
            let adapter = capability.adapters[current.adapter]
        else { return }
        do { try adapter.validate(target: current.target, content: current.content) } catch {
            change(id) { $0.note = (error as? WriteProblem)?.message ?? "Edit this before sending." }
            return
        }
        if let permits = capability.permits, !permits(read(), current) {
            change(id) {
                guard $0.phase == .pending else { return }
                $0.note = "This channel no longer publishes there. Nothing was sent. Decline this review."
            }
            _ = persist()
            return
        }
        var seal: WriteProposal.Sealed?
        change(id) { seal = $0.approve(revision, now: self.now()) }
        guard let seal else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        let operation = seal.operation
        guard persist() else {
            change(id) {
                $0.release(
                    operation, note: "Blot couldn’t save your approval. Nothing was sent.", to: .pending,
                    now: self.now())
            }
            return
        }
        // Authorization can change between the tap and the request. Ask again now.
        let destination = adapter.destination(seal.target)
        let lease = await capability.authorizer.writeLease(for: seal.identity, destination: destination)
        guard let lease, lease.covers(seal.identity, destination: destination) else {
            change(id) {
                $0.release(
                    operation,
                    note:
                        "\(seal.identity.provider) access for \(seal.identity.login) is no longer available."
                        + " Nothing was sent.",
                    to: .notSent, now: self.now())
            }
            _ = persist()
            return
        }
        let request: URLRequest
        do { request = try adapter.request(seal, lease: lease) } catch {
            change(id) {
                $0.release(
                    operation, note: "This couldn’t be prepared. Nothing was sent.", to: .notSent,
                    now: self.now())
            }
            _ = persist()
            return
        }
        // The decision may have been withdrawn while access was checked.
        var handed: WriteProposal.Sealed?
        change(id) {
            handed = $0.beginSending(operation, now: self.now())
            if handed != nil { $0.placed = lease.clock }
        }
        guard handed == seal else { return }
        guard persist() else {
            change(id) {
                if $0.phase == .sending, $0.sealed?.operation == operation { $0.phase = .approved }
                $0.release(
                    operation, note: "Blot couldn’t save before sending. Nothing was sent.", to: .pending,
                    now: self.now())
            }
            return
        }
        let outcome: WriteOutcome
        do {
            let (body, response) = try await capability.transport.send(request)
            outcome = adapter.outcome(seal, status: response.statusCode, body: body)
        } catch {
            outcome = .unknown("No answer arrived. It may have gone through.")
        }
        change(id) { $0.settle(operation, outcome, now: self.now()) }
        _ = persist()
    }

    /// Look for the result of an unconfirmed request. Never sends it again.
    func reconcile(_ id: UUID) async {
        guard !busy.contains(id), let current = proposal(id), current.phase == .unconfirmed,
            let seal = current.sealed, let sent = current.dispatched
        else { return }
        guard let capability, let adapter = capability.adapters[seal.adapter] else {
            change(id) {
                $0.note = "This build can’t check. Open the destination to see whether it went through."
            }
            return
        }
        busy.insert(id)
        defer { busy.remove(id) }
        let destination = adapter.destination(seal.target)
        guard
            let lease = await capability.authorizer.writeLease(for: seal.identity, destination: destination),
            lease.covers(seal.identity, destination: destination)
        else {
            change(id) {
                guard $0.phase == .unconfirmed else { return }
                $0.note =
                    "Reconnect \(seal.identity.login) to check, or open the destination yourself."
                    + " Blot won’t send it again."
            }
            _ = persist()
            return
        }
        let outcome: WriteOutcome
        var lookup: URL?
        do {
            let search = try await adapter.find(
                seal, attempt: WriteAttempt(placed: current.placed, sent: sent, now: now()), lease: lease,
                transport: capability.transport)
            switch search {
            case .found(let url): outcome = .confirmed(url)
            case .absent:
                // Not finding it is not proof. Only a person who looked can decide it is not there.
                outcome = .unknown(
                    "\(seal.identity.provider) shows no result yet. Check there before trying again.")
            case .unclear(let reason, let url):
                outcome = .unknown(reason)
                lookup = url
            }
        } catch {
            outcome = .unknown(
                (error as? WriteProblem)?.message ?? "Couldn’t check right now. Nothing was sent again.")
        }
        change(id) {
            $0.settle(seal.operation, outcome, now: self.now())
            if let lookup, $0.phase == .unconfirmed { $0.lookup = lookup }
        }
        _ = persist()
    }
}

extension Channel {
    /// A correction to the request behind a decision makes the decision stale.
    mutating func withdrawWrites(from turn: UUID, now: Date = .now) {
        for index in writes?.indices ?? 0..<0 where writes?[index].origin == turn {
            writes?[index].withdraw("You changed this request. Ask again for an updated version.", now: now)
        }
    }

    mutating func recoverWrites(now: Date = .now) {
        for index in writes?.indices ?? 0..<0 { writes?[index].recover(now: now) }
    }
}

extension Workspace {
    func write(_ id: UUID) -> WriteProposal? {
        for channel in channels {
            if let match = channel.writes?.first(where: { $0.id == id }) { return match }
        }
        return nil
    }

    mutating func changeWrite(_ id: UUID, _ change: (inout WriteProposal) -> Void) {
        for i in channels.indices {
            guard let j = channels[i].writes?.firstIndex(where: { $0.id == id }) else { continue }
            change(&channels[i].writes![j])
            return
        }
    }

    /// Disconnecting or switching an account clears its undecided approvals.
    /// A request that may already have landed stays visible until it is checked.
    mutating func withdrawWrites(account: UUID, now: Date = .now) {
        for i in channels.indices {
            for j in channels[i].writes?.indices ?? 0..<0
            where channels[i].writes?[j].identity.account == account {
                channels[i].writes?[j].withdraw("This account was disconnected. Nothing was sent.", now: now)
            }
        }
    }
}

/// GitHub's REST API for the two smallest useful publications.
/// Used only behind `WriteCapability` and tested against stubbed HTTP.
enum GitHubWrite {
    static let all: [WriteAdapter] = [PullRequest(), IssueComment()]
    /// Every adapter Blot can describe. A capability lists the ones it may run.
    static let registry = Dictionary(
        uniqueKeysWithValues: (all + [CodingHandoff.CopilotTask()]).map { ($0.id, $0) })
    static let provider = "GitHub"
    private static let api = "https://api.github.com"
    /// Allow for a difference between the phone's clock and GitHub's.
    /// GitHub's clock and the phone's stopwatch may disagree by a few seconds.
    static let skew: TimeInterval = 10
    /// Without GitHub's time of sending, a phone stopwatch is believed for this long only.
    private static let stopwatch: TimeInterval = 900
    private static let maxPages = 5

    private static func clean(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func repository(_ target: [String: String]) throws -> String {
        let repo = target["repo"] ?? ""
        let parts = repo.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard parts.count == 2,
            parts.allSatisfy({ part in
                !part.isEmpty && part.count <= 100 && part != "." && part != ".."
                    && part.unicodeScalars.allSatisfy(allowed.contains)
            })
        else { throw WriteProblem("Use a repository like owner/project.") }
        return repo
    }

    static func branch(_ value: String?) throws -> String {
        let name = value ?? ""
        let banned = CharacterSet(charactersIn: " ~^:?*[\\").union(.controlCharacters).union(.newlines)
        guard !name.isEmpty, name.utf8.count <= 244, !name.hasPrefix("/"), !name.hasSuffix("/"),
            !name.hasPrefix("-"), !name.hasSuffix("."), !name.contains(".."), !name.contains("@{"),
            !name.contains("//"), name.unicodeScalars.allSatisfy({ !banned.contains($0) })
        else { throw WriteProblem("That branch name isn’t valid.") }
        // A look-alike letter from another alphabet makes one branch read as another.
        let letters = name.unicodeScalars.filter { $0.properties.isAlphabetic }
        guard !hidden(name), letters.allSatisfy(\.isASCII) || !letters.contains(where: \.isASCII) else {
            throw WriteProblem("That branch name mixes alphabets or hides characters. Check it on GitHub.")
        }
        return name
    }

    static func prepared(_ url: URL, lease: WriteLease, body: [String: Any]? = nil) throws
        -> URLRequest
    {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Bearer " + lease.secret.value, forHTTPHeaderField: "Authorization")
        if let body {
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        }
        return request
    }

    private static func refusal(_ status: Int, _ login: String, _ repo: String) -> String {
        switch status {
        case 401: return "GitHub no longer accepts \(login)’s access. Nothing was sent."
        case 403, 429: return "GitHub refused this for \(login), or limited requests. Nothing was sent."
        case 404: return "\(login) can’t write to \(repo), or it no longer exists. Nothing was sent."
        case 422: return "GitHub rejected this as invalid or already existing. Nothing was sent."
        default: return "GitHub declined the request. Nothing was sent."
        }
    }

    /// Only a created object with a link inside the approved repository counts as done.
    private static func classify(
        _ sealed: WriteProposal.Sealed, status: Int, body: Data, accepts: (URL) -> Bool
    ) -> WriteOutcome {
        let repo = sealed.target["repo"] ?? ""
        switch status {
        case 201:
            if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                let link = (json["html_url"] as? String).flatMap(URL.init(string:)), accepts(link)
            {
                return .confirmed(link)
            }
            return .unknown("GitHub answered without a usable link. It may have gone through.")
        case 408, 500...599, 200...299:
            return .unknown("GitHub didn’t confirm the result. It may have gone through.")
        default: return .refused(refusal(status, sealed.identity.login, repo))
        }
    }

    static func link(_ url: URL, in repo: String, kinds: [String], fragment: String? = nil) -> Bool {
        guard url.scheme == "https", url.host == "github.com", url.user == nil, url.port == nil,
            url.query == nil
        else { return false }
        let path = url.path.split(separator: "/").map(String.init)
        guard path.count == 4, (path[0] + "/" + path[1]).caseInsensitiveCompare(repo) == .orderedSame,
            kinds.contains(path[2]), let number = Int(path[3]), number > 0
        else { return false }
        guard let fragment else { return url.fragment == nil }
        guard let found = url.fragment, found.hasPrefix(fragment),
            let id = Int(found.dropFirst(fragment.count)), id > 0
        else { return false }
        return true
    }

    private static func rows(
        _ url: URL, lease: WriteLease, transport: WriteTransport
    ) async throws -> (list: [[String: Any]], clock: Date) {
        let (data, response) = try await transport.send(try prepared(url, lease: lease))
        guard response.statusCode == 200,
            let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
            let clock = response.value(forHTTPHeaderField: "Date").flatMap(httpDate)
        else { throw WriteProblem("GitHub couldn’t be checked right now. Nothing was sent again.") }
        return (list, clock)
    }

    static func httpDate(_ text: String) -> Date? {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(identifier: "GMT")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return format.date(from: text)
    }

    /// The earliest moment on GitHub's clock at which the result can have been created.
    /// With GitHub's time from just before sending, that is the answer. Without it, the phone says
    /// how long ago it sent and GitHub's clock at the check does the rest. A phone whose clock
    /// jumped in between is not trusted: the result stays unknown.
    static func attempted(_ attempt: WriteAttempt, clock: Date) throws -> Date {
        if let placed = attempt.placed { return placed.addingTimeInterval(-skew) }
        let elapsed = attempt.now.timeIntervalSince(attempt.sent)
        guard elapsed >= 0, elapsed <= stopwatch else {
            throw WriteProblem("Blot can’t tell when this was sent. Check GitHub before trying again.")
        }
        return clock.addingTimeInterval(-elapsed - skew)
    }

    /// Characters a review card cannot show: bidirectional controls, zero-width and tag characters,
    /// and other controls. An emoji may keep its joiner and variation selector.
    private static func hidden(_ text: String) -> Bool {
        var last: Unicode.Scalar?
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            defer { last = scalar }
            if scalar == "\n" || scalar == "\r" || scalar == "\t" { continue }
            let kind = scalar.properties.generalCategory
            let unseen =
                kind == .control || kind == .format || kind == .privateUse || kind == .surrogate
                || kind == .unassigned || kind == .lineSeparator || kind == .paragraphSeparator
                || scalar.properties.isDefaultIgnorableCodePoint
            guard unseen else { continue }
            if scalar.value == 0xFE0F || scalar.value == 0x200D,
                let last, last.properties.isEmoji || last.value == 0xFE0F, last.value > 0x7F
            {
                continue
            }
            // A keycap such as 1️⃣ is a digit, the selector and the enclosing key.
            if scalar.value == 0xFE0F, let last, last.isASCII, last.properties.isEmoji,
                index + 1 < scalars.count, scalars[index + 1].value == 0x20E3
            {
                continue
            }
            return true
        }
        return false
    }

    private static func shown(_ text: String?, _ label: String) throws {
        guard !hidden(text ?? "") else {
            throw WriteProblem(
                "Remove the hidden characters from the \(label). They would be sent but not shown.")
        }
    }

    private static func date(_ row: [String: Any]) -> Date? {
        (row["created_at"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
    }

    private static func author(_ row: [String: Any], is login: String) -> Bool {
        ((row["user"] as? [String: Any])?["login"] as? String)?.caseInsensitiveCompare(login) == .orderedSame
    }

    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    struct PullRequest: WriteAdapter {
        let id = "github.pull-request"
        let title = "Open a pull request"
        let action = "Open PR"
        let done = "Pull request opened"
        let targetFields = [
            WriteField(key: "repo", label: "Repository"), WriteField(key: "base", label: "Into"),
            WriteField(key: "head", label: "From"),
        ]
        let contentFields = [
            WriteField(key: "title", label: "Title"),
            WriteField(key: "body", label: "Description", multiline: true),
        ]

        func validate(target: [String: String], content: [String: String]) throws {
            _ = try repository(target)
            let base = try branch(target["base"])
            let head = try branch(target["head"])
            guard base != head else { throw WriteProblem("Choose two different branches.") }
            let title = content["title"] ?? ""
            // What is shown is what is sent, so nothing is trimmed on the way out.
            guard title == clean(title) else { throw WriteProblem("Remove the space around the title.") }
            guard !title.isEmpty, title.count <= 256, !title.contains(where: \.isNewline) else {
                throw WriteProblem("Add a one-line title of up to 256 characters.")
            }
            guard (content["body"] ?? "").utf8.count <= 65_536 else {
                throw WriteProblem("Shorten the description.")
            }
            try shown(title, "title")
            try shown(content["body"], "description")
        }

        func destination(_ target: [String: String]) -> String { target["repo"] ?? "" }

        func effect(target: [String: String], identity: WriteProposal.Identity) -> String {
            "Opens a pull request in \(target["repo"] ?? "") as \(identity.login), proposing"
                + " \(target["head"] ?? "") for \(target["base"] ?? ""). People watching the repository"
                + " are notified. It does not merge or change code."
        }

        func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest {
            try validate(target: sealed.target, content: sealed.content)
            let repo = try repository(sealed.target)
            return try prepared(
                URL(string: "\(api)/repos/\(repo)/pulls")!, lease: lease,
                body: [
                    "title": sealed.content["title"] ?? "", "body": sealed.content["body"] ?? "",
                    "head": sealed.target["head"] ?? "", "base": sealed.target["base"] ?? "",
                ])
        }

        func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome {
            classify(sealed, status: status, body: body) {
                link($0, in: sealed.target["repo"] ?? "", kinds: ["pull"])
            }
        }

        func find(
            _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease,
            transport: WriteTransport
        ) async throws -> WriteSearch {
            let repo = try repository(sealed.target)
            let owner = repo.split(separator: "/")[0]
            var parts = URLComponents(string: "\(api)/repos/\(repo)/pulls")!
            parts.queryItems = [
                URLQueryItem(name: "state", value: "all"),
                URLQueryItem(name: "head", value: "\(owner):\(sealed.target["head"] ?? "")"),
                URLQueryItem(name: "base", value: sealed.target["base"]),
                URLQueryItem(name: "per_page", value: "100"),
            ]
            let (list, clock) = try await rows(parts.url!, lease: lease, transport: transport)
            let earliest = try attempted(attempt, clock: clock)
            guard list.count < 100 else {
                throw WriteProblem("Too many pull requests to check here. Open GitHub to confirm.")
            }
            // Only one pull request with the same branches and exact title, opened by this account
            // since the attempt began, is the result. Anything else stays unknown for a person to check.
            let matches = list.compactMap { row -> URL? in
                guard author(row, is: sealed.identity.login), let created = date(row),
                    created >= earliest,
                    (row["head"] as? [String: Any])?["ref"] as? String == sealed.target["head"],
                    (row["base"] as? [String: Any])?["ref"] as? String == sealed.target["base"],
                    let title = row["title"] as? String, title == sealed.content["title"],
                    let url = (row["html_url"] as? String).flatMap(URL.init(string:)),
                    link(url, in: repo, kinds: ["pull"])
                else { return nil }
                return url
            }
            if matches.count == 1 { return .found(matches[0]) }
            return .unclear(
                matches.isEmpty
                    ? "Blot found no matching pull request. Check GitHub before trying again."
                    : "More than one pull request matches. Check GitHub before trying again.",
                URL(string: "https://github.com/\(repo)/pulls")!)
        }
    }

    struct IssueComment: WriteAdapter {
        let id = "github.issue-comment"
        let title = "Post a comment"
        let action = "Post comment"
        let done = "Comment posted"
        let targetFields = [
            WriteField(key: "repo", label: "Repository"),
            WriteField(key: "number", label: "Issue or pull request"),
        ]
        let contentFields = [WriteField(key: "body", label: "Comment", multiline: true)]

        private func number(_ target: [String: String]) throws -> Int {
            guard let text = target["number"], let number = Int(text), number > 0, String(number) == text
            else { throw WriteProblem("Choose an issue or pull request number.") }
            return number
        }

        func validate(target: [String: String], content: [String: String]) throws {
            _ = try repository(target)
            _ = try number(target)
            let body = clean(content["body"])
            guard !body.isEmpty else { throw WriteProblem("Write a comment first.") }
            guard (content["body"] ?? "").utf8.count <= 65_536 else {
                throw WriteProblem("Shorten the comment.")
            }
            try shown(content["body"], "comment")
        }

        func destination(_ target: [String: String]) -> String { target["repo"] ?? "" }

        func effect(target: [String: String], identity: WriteProposal.Identity) -> String {
            "Posts a comment on #\(target["number"] ?? "") in \(target["repo"] ?? "") as"
                + " \(identity.login). Participants are notified."
        }

        func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest {
            try validate(target: sealed.target, content: sealed.content)
            let repo = try repository(sealed.target)
            return try prepared(
                URL(string: "\(api)/repos/\(repo)/issues/\(try number(sealed.target))/comments")!,
                lease: lease, body: ["body": sealed.content["body"] ?? ""])
        }

        func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome {
            classify(sealed, status: status, body: body) {
                link(
                    $0, in: sealed.target["repo"] ?? "", kinds: ["issues", "pull"], fragment: "issuecomment-")
            }
        }

        func find(
            _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease,
            transport: WriteTransport
        ) async throws -> WriteSearch {
            let repo = try repository(sealed.target)
            let issue = try number(sealed.target)
            let wanted = normalized(sealed.content["body"] ?? "")
            let comments = "\(api)/repos/\(repo)/issues/\(issue)/comments"
            // The phone's clock never filters results. Without GitHub's time of sending, one small
            // read first asks GitHub what time it is.
            let earliest: Date
            if attempt.placed != nil {
                earliest = try attempted(attempt, clock: attempt.now)
            } else {
                var first = URLComponents(string: comments)!
                first.queryItems = [URLQueryItem(name: "per_page", value: "1")]
                let clock = try await rows(first.url!, lease: lease, transport: transport).clock
                earliest = try attempted(attempt, clock: clock)
            }
            var matches = [URL]()
            pages: do {
                for page in 1...maxPages {
                    var parts = URLComponents(string: comments)!
                    parts.queryItems = [
                        URLQueryItem(name: "since", value: ISO8601DateFormatter().string(from: earliest)),
                        URLQueryItem(name: "per_page", value: "100"),
                        URLQueryItem(name: "page", value: String(page)),
                    ]
                    let list = try await rows(parts.url!, lease: lease, transport: transport).list
                    for row in list {
                        guard author(row, is: sealed.identity.login), let created = date(row),
                            created >= earliest,
                            let text = row["body"] as? String, normalized(text) == wanted,
                            let url = (row["html_url"] as? String).flatMap(URL.init(string:)),
                            link(url, in: repo, kinds: ["issues", "pull"], fragment: "issuecomment-")
                        else { continue }
                        matches.append(url)
                    }
                    if list.count < 100 { break pages }
                }
                throw WriteProblem("Too many new comments to check here. Open GitHub to confirm.")
            }
            if matches.count == 1 { return .found(matches[0]) }
            return .unclear(
                matches.isEmpty
                    ? "Blot found no matching comment. Check GitHub before trying again."
                    : "More than one comment matches. Check GitHub before trying again.",
                URL(string: "https://github.com/\(repo)/issues/\(issue)")!)
        }
    }
}

#if DEBUG
    extension WriteCapability {
        /// The fictional tour alone gets a stand-in. It never touches the network.
        static func tour(_ tour: Bool, arguments: [String] = ProcessInfo.processInfo.arguments)
            -> WriteCapability?
        {
            if tour, arguments.contains("--personal-tour") {
                let event = TourCalendarEvent()
                return WriteCapability(authorizer: TourWriteAccess(), transport: event, adapters: [event])
            }
            if tour, arguments.contains("--handoff-tour") { return CodingHandoff.tour(arguments) }
            guard tour, arguments.contains("--write-tour"), !arguments.contains("--write-off") else {
                return nil
            }
            return WriteCapability(
                authorizer: TourWriteAccess(),
                transport: TourWriteWire(silent: arguments.contains("--write-timeout")))
        }
    }

    /// A household decision for the personal tour. It exists only in Debug and reaches no calendar.
    struct TourCalendarEvent: WriteAdapter, WriteTransport {
        let id = "tour.calendar-event"
        let title = "Add a calendar event"
        let action = "Add event"
        let done = "Event added"
        let targetFields = [
            WriteField(key: "calendar", label: "Calendar"), WriteField(key: "when", label: "When"),
        ]
        let contentFields = [
            WriteField(key: "title", label: "Title"),
            WriteField(key: "notes", label: "Notes", multiline: true),
        ]
        private let link = URL(string: "https://calendar.example/family/boiler-service")!

        func validate(target: [String: String], content: [String: String]) throws {
            let title = content["title"] ?? ""
            guard !title.isEmpty, title.count <= 120, !title.contains(where: \.isNewline),
                title == title.trimmingCharacters(in: .whitespaces)
            else { throw WriteProblem("Add a one-line title of up to 120 characters.") }
            guard (content["notes"] ?? "").count <= 1_000 else { throw WriteProblem("Shorten the notes.") }
        }

        func destination(_ target: [String: String]) -> String { target["calendar"] ?? "" }

        func effect(target: [String: String], identity: WriteProposal.Identity) -> String {
            "Adds one event to the \(target["calendar"] ?? "") calendar. Everyone who shares it will see it."
                + " It does not invite anyone or change other events."
        }

        func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest {
            try validate(target: sealed.target, content: sealed.content)
            var request = URLRequest(url: link)
            request.httpMethod = "POST"
            request.httpBody = try JSONEncoder().encode(["target": sealed.target, "content": sealed.content])
            return request
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            (Data(), HTTPURLResponse(url: link, statusCode: 201, httpVersion: nil, headerFields: nil)!)
        }

        func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome {
            status == 201 ? .confirmed(link) : .refused("The calendar did not add it.")
        }

        func find(
            _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease,
            transport: WriteTransport
        ) async throws -> WriteSearch {
            .unclear("Demo only. Nothing was added to your calendar.", link)
        }
    }

    /// Fictional access for the demo. It holds no credential and reaches no service.
    @MainActor private final class TourWriteAccess: WriteAuthorizer {
        func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
            WriteLease(identity: identity, destinations: [destination], secret: WriteSecret("fictional"))
        }
    }

    /// Answers from memory. Nothing leaves the simulator.
    private actor TourWriteWire: WriteTransport {
        private let silent: Bool
        private var rows: [String: [[String: Any]]] = [:]

        init(silent: Bool) {
            self.silent = silent
        }

        func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            try await Task.sleep(for: .milliseconds(600))
            guard let url = request.url else { throw URLError(.badURL) }
            let body: Data
            let status: Int
            switch request.httpMethod {
            case "POST":
                let fields = try JSONDecoder().decode([String: String].self, from: request.httpBody ?? Data())
                var row: [String: Any] = fields
                row["created_at"] = ISO8601DateFormatter().string(from: .now)
                row["user"] = ["login": "finn-example"]
                if url.path.hasSuffix("/comments") {
                    row["html_url"] = "https://github.com/example-studio/checkout/issues/12#issuecomment-1"
                } else if url.path.hasSuffix("/pulls"), let head = fields["head"], let base = fields["base"] {
                    row["html_url"] = "https://github.com/example-studio/checkout/pull/7"
                    row["head"] = ["ref": head]
                    row["base"] = ["ref": base]
                } else {
                    throw URLError(.badURL)
                }
                // Lose the reply, not the approved revision that a later read should find.
                rows[url.path, default: []].append(row)
                if silent { throw URLError(.timedOut) }
                body = try JSONSerialization.data(withJSONObject: row)
                status = 201
            case "GET":
                body = try JSONSerialization.data(withJSONObject: rows[url.path] ?? [])
                status = 200
            default: throw URLError(.unsupportedURL)
            }
            let clock = DateFormatter()
            clock.locale = Locale(identifier: "en_US_POSIX")
            clock.timeZone = TimeZone(identifier: "GMT")
            clock.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
            return (
                body,
                HTTPURLResponse(
                    url: url, statusCode: status, httpVersion: nil,
                    headerFields: ["Date": clock.string(from: .now)])!
            )
        }
    }
#endif

#if DEBUG
    extension Workspace {
        /// A fictional fix that was asked for explicitly, then a request to publish it.
        static var writeExample: Workspace {
            let me = WriteProposal.Identity(account: UUID(), provider: "GitHub", login: "finn-example")
            let ask = "Open a pull request for the trial label fix."
            var studio = Channel(name: "Studio", pinned: true)
            let turn = Turn(
                prompt: ask,
                workers: [
                    Worker(
                        title: "Trial label", instructions: [ask], phase: .finished,
                        answer:
                            "The fix is on fix/trial-label. Review the pull request below before it is opened."
                    )
                ])
            let reply = "Reply on issue 12 that the fix covers it."
            let second = Turn(
                prompt: reply,
                workers: [
                    Worker(
                        title: "Issue reply", instructions: [reply], phase: .finished,
                        answer: "Here is the comment for your review.")
                ])
            studio.turns = [turn, second]
            studio.anchor = turn.id
            studio.writes = [
                WriteProposal(
                    channel: studio.id, origin: turn.id, adapter: "github.pull-request", identity: me,
                    target: ["repo": "example-studio/checkout", "base": "main", "head": "fix/trial-label"],
                    content: [
                        "title": "Restore the one-tap trial label",
                        "body": "Starting a trial took two taps after the confirmation step was added."
                            + " This restores the original label and keeps the confirmation for paid plans.",
                    ], preview: "Checkout.swift +6 −14\nTrialTests.swift +22"),
                WriteProposal(
                    channel: studio.id, origin: second.id, adapter: "github.issue-comment", identity: me,
                    target: ["repo": "example-studio/checkout", "number": "12"],
                    content: ["body": "Confirmed on iOS 26. The trial label fix covers it."]),
            ]
            var result = Workspace()
            result.channels.append(studio)
            result.open(studio.id)
            return result
        }
    }
#endif

import Foundation

struct Tokens: Codable, Equatable {
    let accessToken: String
    let refreshToken: String?
    let idToken: String?
    let expiresIn: Double
    let tokenType: String
    let scope: String?
    var saved: Date?
    var earliestRefresh: EarliestRefresh? = nil

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case idToken = "id_token"
        case expiresIn = "expires_in"
        case tokenType = "token_type"
        case scope, saved
        case earliestRefresh = "earliest_refresh_at"
    }

    var expiry: Date? { saved?.addingTimeInterval(expiresIn) }

    /// Only a floor inside this refresh token's documented 30-day lifetime is
    /// honored. Anything else is treated as absent, never as a longer wait.
    var refreshFloor: Date? {
        guard let saved, let date = earliestRefresh?.date, date > saved,
            date <= saved.addingTimeInterval(30 * 86400)
        else { return nil }
        return date
    }
}

/// The token reference lists `earliest_refresh_at` without a type. Accept Unix
/// seconds or an ISO 8601 date. An unreadable value must not fail the exchange.
struct EarliestRefresh: Codable, Equatable {
    let date: Date?

    init(_ date: Date?) { self.date = date }

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer()
        if let seconds = try? value.decode(Double.self) {
            date = Self.unix(seconds)
        } else if let text = try? value.decode(String.self) {
            date = Double(text).flatMap(Self.unix) ?? Self.parse(text)
        } else {
            date = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var value = encoder.singleValueContainer()
        if let date { try value.encode(date.timeIntervalSince1970) } else { try value.encodeNil() }
    }

    private static func unix(_ seconds: Double) -> Date? {
        guard seconds.isFinite, seconds > 0 else { return nil }
        // Millisecond timestamps are thirteen digits for any current date.
        return Date(timeIntervalSince1970: seconds >= 100_000_000_000 ? seconds / 1000 : seconds)
    }

    private static func parse(_ text: String) -> Date? {
        guard text.utf8.count <= 40 else { return nil }
        let parser = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [
            [.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds],
        ] {
            parser.formatOptions = options
            if let date = parser.date(from: text) { return date }
        }
        return nil
    }
}

enum AccountStatus: Equatable, Sendable {
    case signedOut
    case planOff(String)
    case enabled(String)

    var planLabel: String? {
        if case .enabled(let label) = self { return label }
        return nil
    }

    var identity: String? {
        switch self {
        case .signedOut: return nil
        case .planOff(let label), .enabled(let label): return label
        }
    }

    var summary: String {
        switch self {
        case .signedOut: return "Signed out"
        case .planOff: return "Plan usage off"
        case .enabled: return "Saved"
        }
    }

    var action: String {
        switch self {
        case .signedOut: return "Continue with ChatGPT"
        case .planOff: return "Enable ChatGPT plan"
        case .enabled: return "Check plan access"
        }
    }
}

struct LocalAccountStatus: Equatable, Sendable {
    let owner: UUID?
    let status: AccountStatus
}

/// Only a local workspace key is used. Keep the original primary preference
/// for existing installations, without applying it to newly added accounts.
struct PlanWelcome {
    let slot: AccountSlot

    private var key: String {
        slot == .primary ? "planAcknowledged" : "planAcknowledged." + slot.key
    }

    func needed(for status: AccountStatus, defaults: UserDefaults = .standard) -> Bool {
        status.planLabel != nil && !defaults.bool(forKey: key)
    }

    func acknowledge(defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: key)
    }
}

struct Registration: Codable {
    var host = "urn:uuid:" + UUID().uuidString.lowercased()
    var client: String?
    var subject: String?
    var label: String?
    var tokens: Tokens?
    var scope = ""
    var hint: String?
    var needsConsent: Bool?
    // Only used to end a session when identity was verified without a plan grant.
    var revocationOnly: String?
    // An interrupted sign-out may only resume revocation. This field can
    // never be used for authentication, refresh or account selection.
    var pendingRevocation: String?
    // Persist before dispatch. A crash can lose a rotated response, so a
    // later process must never submit the predecessor again for renewal.
    var rotation: UUID?
    // Only this registration's refresh endpoint is waiting. No automatic retry.
    var renewAfter: Date?

    var status: AccountStatus {
        guard rotation == nil, pendingRevocation == nil, let label, subject != nil, client != nil else {
            return .signedOut
        }
        if needsConsent == true, hint != nil { return .planOff(label) }
        guard needsConsent != true, tokens != nil, Grant.permitsInference(scope) else { return .signedOut }
        return .enabled(label)
    }

    var partition: UUID?
    var owner: UUID?
    var number: Int?

    var slot: AccountSlot { AccountSlot(id: partition) }

    mutating func clearSession() {
        rotation = nil
        renewAfter = nil
        tokens = nil
        hint = nil
        revocationOnly = nil
        pendingRevocation = nil
        scope = ""
    }
}

/// A display snapshot with no OAuth identifiers or secrets.
struct SavedAccount: Identifiable, Equatable {
    let id: AccountSlot
    let label: String
    let number: Int
    let status: AccountStatus
    let cleanupPending: Bool
    private let interruptedRotation: UUID?
    var requiresSignIn: Bool { interruptedRotation != nil }
    private let owner: UUID?

    init?(_ registration: Registration) {
        guard registration.client != nil, let label = registration.label else { return nil }
        id = registration.slot
        self.label = label
        number = registration.number ?? 1
        status = registration.status
        owner = registration.owner
        cleanupPending = registration.pendingRevocation != nil
        interruptedRotation = cleanupPending ? nil : registration.rotation
    }
}

/// A single coordinator across workspace switches serializes rotation per registration.
/// The synchronous storage boundary keeps each read-modify-write in one actor turn.
actor Sessions {
    private let load: (AccountSlot) throws -> Registration
    private let readLocal: (AccountSlot) throws -> Registration?
    private let save: (Registration) throws -> Void
    private let refresh: (String, String) async throws -> Tokens
    private let revoke: (String, String) async throws -> Void
    private let delay: (UInt64) async throws -> Void
    private var renewals = [AccountSlot: Task<String?, Error>]()
    private var signingOut = Set<AccountSlot>()
    // An interrupted first sign-in may already have allocated a public client ID.
    // Retain only that ID for one new consent attempt, never the code or verifier.
    private var retryRegistration: (slot: AccountSlot, host: String, client: String)?

    // Blot presents one browser at a time. A newer presentation supersedes even
    // an exchange that is already waiting for a signature check.
    private var authorization: (slot: AccountSlot, state: String, exchanging: Bool)?

    func begin(_ slot: AccountSlot, redirect: String) throws -> Attempt {
        try requireIdle(slot)
        let record = try load(slot)
        let attempt = Attempt(
            generation: generations[slot],
            registration: try beginRegistration(record), savedClient: record.client, host: record.host,
            redirect: redirect,
            askAgain: record.needsConsent == true, identityHint: record.hint)
        try attempt.validate()
        authorization = (slot, attempt.state, false)
        return attempt
    }

    /// Safari teardown can arrive after a retry or an accepted callback.
    /// Only the still-waiting presentation owns this cancellation.
    @discardableResult
    func abandonAuthorization(_ slot: AccountSlot, state: String) -> Bool {
        guard authorization?.slot == slot, authorization?.state == state,
            authorization?.exchanging == false
        else { return false }
        authorization = nil
        return true
    }

    func finish(
        _ slot: AccountSlot, _ attempt: Attempt, _ callback: Callback,
        exchange: (TokenExchange) async throws -> Tokens,
        verify: (String, String, String) async throws -> (subject: String, email: String?),
        saved: () throws -> [Registration]
    ) async throws
        -> String
    {
        try Task.checkCancellation()
        try requireIdle(slot)
        guard authorization?.slot == slot, authorization?.state == attempt.state,
            authorization?.exchanging == false, attempt.generation == generations[slot]
        else { throw Problem.invalid }
        authorization?.exchanging = true
        defer {
            if authorization?.state == attempt.state { authorization = nil }
        }
        let result: Tokens
        let jwt: String
        let user: (subject: String, email: String?)
        do {
            result = try await exchange(.authorization(attempt, callback))
            try Task.checkCancellation()
            guard authorization?.state == attempt.state, let identity = result.idToken, !identity.isEmpty
            else {
                throw Problem.invalid
            }
            jwt = identity
            user = try await verify(jwt, callback.client, attempt.nonce)
        } catch let failure as AccessFailure {
            throw failure.problem
        } catch {
            try Task.checkCancellation()
            guard authorization?.state == attempt.state else { throw Problem.invalid }
            let message: String
            if let failure = error as? AuthorizationUnavailable {
                let reason =
                    failure.throttled
                    ? "OpenAI is limiting sign-in requests."
                    : "OpenAI sign-in is temporarily unavailable."
                message = reason + " " + failure.retryMessage + " Your draft is saved."
            } else if error is ExpiredCode {
                message =
                    "That sign-in code expired or was declined. Start a new sign-in. Your draft is saved."
            } else if let network = error as? URLError,
                [
                    .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotFindHost,
                    .cannotConnectToHost, .dnsLookupFailed,
                ].contains(network.code)
            {
                message =
                    "Blot lost contact with OpenAI. Check your connection and sign in again. Your draft is saved."
            } else {
                throw error
            }
            try retainRegistrationForRetry(
                slot: slot, host: attempt.host, client: callback.client, generation: attempt.generation)
            throw Problem(message)
        }
        try Task.checkCancellation()
        var record = try load(slot)
        try requireIdle(slot)
        guard authorization?.state == attempt.state, attempt.generation == generations[slot],
            record.client == attempt.savedClient,
            record.host == attempt.host
        else { throw Problem.invalid }
        guard record.subject == nil || record.subject == user.subject else {
            throw Problem.wrongRegistration
        }
        let registrations = try saved()
        guard !registrations.contains(where: { $0.client == callback.client && $0.slot != slot }) else {
            throw Problem("This workspace is already saved. Choose its existing account.")
        }
        if record.number == nil {
            record.number = slot == .primary ? 1 : 1 + (registrations.compactMap(\.number).max() ?? 1)
        }
        if record.owner == nil { record.owner = UUID() }
        record.client = callback.client
        record.subject = user.subject
        record.label = user.email ?? "ChatGPT"
        record.hint = jwt
        record.scope = ""
        do {
            try install(result, into: record)
        } catch {
            #if targetEnvironment(simulator)
                if (error as? Problem)?.recovery == .consent { SessionMilestone.identityOnly.record() }
            #endif
            throw error
        }
        #if targetEnvironment(simulator)
            SessionMilestone.planGranted.record()
        #endif
        return record.label ?? "ChatGPT"
    }

    func beginRegistration(_ record: Registration) throws -> String? {
        try requireIdle(record.slot)
        guard record.pendingRevocation == nil else { throw Problem.login }
        defer { retryRegistration = nil }
        if let client = record.client { return client }
        guard let retry = retryRegistration, retry.slot == record.slot, retry.host == record.host else {
            return nil
        }
        return retry.client
    }

    func retainRegistrationForRetry(slot: AccountSlot, host: String, client: String, generation: UUID?) throws
    {
        try requireIdle(slot)
        guard generation == generations[slot] else { throw Problem.invalid }
        let record = try load(slot)
        guard record.host == host, record.client == nil || record.client == client,
            !client.isEmpty, client != "dynamic_agent_client"
        else { throw Problem.invalid }
        if record.client == nil {
            retryRegistration = (slot, host, client)
        }
    }
    private(set) var generations = [AccountSlot: UUID]()

    init(
        load: @escaping (AccountSlot) throws -> Registration,
        save: @escaping (Registration) throws -> Void,
        refresh: @escaping (String, String) async throws -> Tokens,
        revoke: @escaping (String, String) async throws -> Void,
        delay: @escaping (UInt64) async throws -> Void = { try await Task.sleep(nanoseconds: $0) },
        readLocal: ((AccountSlot) throws -> Registration?)? = nil
    ) {
        self.load = load
        self.readLocal = readLocal ?? load
        self.save = save
        self.refresh = refresh
        self.revoke = revoke
        self.delay = delay
    }

    func requireIdle(_ slot: AccountSlot) throws {
        guard !signingOut.contains(slot), renewals[slot] == nil else {
            throw Problem("Account update in progress. Try again in a moment.")
        }
    }

    func install(_ next: Tokens, into registration: Registration) throws {
        guard registration.pendingRevocation == nil else { throw Problem.login }
        var record = registration
        record.rotation = nil
        record.renewAfter = nil
        record.scope = next.scope ?? record.scope
        let authorized = Grant.permitsInference(record.scope)
        record.needsConsent = !authorized
        guard authorized else {
            // Preserve the verified subject and ID hint for explicit reauthorization.
            // Never put the identity-only access token into the inference path.
            record.tokens = nil
            record.revocationOnly = next.refreshToken.flatMap { $0.isEmpty ? nil : $0 }
            try save(record)
            throw Problem.planOff
        }
        guard next.refreshToken?.isEmpty == false else {
            record.clearSession()
            try save(record)
            throw Problem.login
        }
        record.revocationOnly = nil
        record.tokens = next
        try save(record)
    }

    func access(_ slot: AccountSlot) async throws -> String {
        try Task.checkCancellation()
        guard !signingOut.contains(slot) else { throw Problem.login }
        let generation = generations[slot]
        let task: Task<String?, Error>
        if let existing = renewals[slot] {
            task = existing
        } else {
            var record = try load(slot)
            guard record.rotation == nil else { throw Problem.uncertainRenewal }
            guard record.status.planLabel != nil, let tokens = record.tokens,
                let client = record.client, let secret = tokens.refreshToken, !secret.isEmpty
            else { throw Problem.login }
            let now = Date()
            if let expiry = tokens.expiry {
                if expiry > now.addingTimeInterval(30) { return tokens.accessToken }
                // Never refresh before the floor OpenAI returned with these
                // tokens. The access token stays usable until it expires.
                if let floor = tokens.refreshFloor, floor > now {
                    if expiry > now { return tokens.accessToken }
                    throw Problem.renewalDelayed(until: floor)
                }
            }
            if let deadline = record.renewAfter, deadline > Date() {
                throw Problem.renewalDelayed(until: deadline)
            }
            let rotation = UUID()
            record.renewAfter = nil
            record.rotation = rotation
            try save(record)
            task = Task {
                defer { renewals[slot] = nil }
                let next: Tokens
                do {
                    next = try await refresh(client, secret)
                } catch {
                    guard !signingOut.contains(slot) else { throw Problem.login }
                    var current = try load(slot)
                    guard current.rotation == rotation, current.client == client, current.tokens == tokens
                    else { throw Problem.login }
                    // A provider rejection or a connection that never opened
                    // cannot have returned a replacement. A lost reply can.
                    let offline =
                        (error as? URLError).map {
                            [
                                .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed,
                                .cannotConnectToHost,
                                .dataNotAllowed, .internationalRoamingOff,
                            ].contains($0.code)
                        } ?? false
                    guard offline || error is AuthorizationUnavailable || error is AccessFailure
                    else { throw Problem.uncertainRenewal }
                    current.rotation = nil
                    if let seconds = (error as? AuthorizationUnavailable)?.retryAfter {
                        current.renewAfter = Date().addingTimeInterval(TimeInterval(seconds))
                    }
                    if error as? AccessFailure == .revoked {
                        // Clear the unusable tokens. The retained ID token is
                        // only a hint that returns the person to this account.
                        let hint = current.hint
                        current.clearSession()
                        current.hint = hint
                    }
                    try save(current)
                    if let deadline = current.renewAfter { throw Problem.renewalDelayed(until: deadline) }
                    if let failure = error as? AccessFailure { throw failure.problem }
                    if offline { throw error }
                    if let failure = error as? AuthorizationUnavailable, failure.throttled {
                        throw Problem.renewalFailure(
                            "OpenAI is limiting session renewals. " + failure.retryMessage)
                    }
                    throw Problem.renewalFailure(
                        "OpenAI couldn’t renew this session right now. Try again later.")
                }
                // A replacement issued after sign-out belongs only to the
                // revocation path. Never reinstall it as an active session.
                if signingOut.contains(slot) { return next.refreshToken }
                do {
                    let current = try load(slot)
                    guard current.rotation == rotation, current.tokens == tokens, current.client == client
                    else { throw Problem.login }
                    try install(next, into: current)
                } catch let error as Problem where error.recovery == .consent || error.recovery == .login {
                    throw error
                } catch {
                    throw Problem.uncertainRenewal
                }
                #if targetEnvironment(simulator)
                    SessionMilestone.sessionRenewed.record()
                #endif
                return nil
            }
            renewals[slot] = task
        }
        _ = try await task.value
        try Task.checkCancellation()
        guard generation == generations[slot], !signingOut.contains(slot) else { throw Problem.login }
        let current = try load(slot)
        guard current.status.planLabel != nil, let token = current.tokens
        else { throw Problem.login }
        return token.accessToken
    }

    static func checkStatus(_ status: Int?) throws {
        if let status, (500...599).contains(status) { throw URLError(.badServerResponse) }
        guard status == 200 else { throw Problem.invalid }
    }

    // A rotation shared by live callers is still in progress. Only a
    // checkpoint without its task requires the user to sign in again.
    func displayRecord(_ stored: Registration) -> Registration {
        var record = stored
        if renewals[record.slot] != nil && !signingOut.contains(record.slot) { record.rotation = nil }
        return record
    }

    func status(_ slot: AccountSlot) async throws -> AccountStatus {
        guard !signingOut.contains(slot) else { return .signedOut }
        let record = try load(slot)
        guard record.pendingRevocation != nil else { return displayRecord(record).status }
        try await disconnect(slot)
        return .signedOut
    }

    func localStatus(_ slot: AccountSlot) throws -> LocalAccountStatus? {
        guard !signingOut.contains(slot), authorization?.slot != slot else { return nil }
        guard let record = try readLocal(slot) else {
            return LocalAccountStatus(owner: nil, status: .signedOut)
        }
        guard record.slot == slot else { throw Problem.invalid }
        return LocalAccountStatus(
            owner: record.subject == nil ? nil : record.owner, status: displayRecord(record).status)
    }

    /// Match Keychain and history with a local random identifier, never email or OAuth data.
    func owner(_ slot: AccountSlot) throws -> UUID? {
        var record = try load(slot)
        guard record.subject != nil else { return nil }
        if record.owner == nil {
            record.owner = UUID()
            try save(record)
        }
        return record.owner
    }

    // An interrupted renewal leaves no usable session. Only the exact
    // abandoned rotation shown in the picker can be cleared this way.
    func disconnectInterrupted(_ profile: SavedAccount) async throws {
        guard profile.requiresSignIn, renewals[profile.id] == nil,
            try SavedAccount(load(profile.id)) == profile
        else { throw Problem("This account changed. Check the account list again.") }
        try await disconnect(profile.id)
    }

    func disconnectSaved(_ profile: SavedAccount, excluding active: AccountSlot) async throws {
        guard profile.id != active,
            profile.status != .signedOut || profile.cleanupPending,
            try SavedAccount(displayRecord(load(profile.id))) == profile
        else {
            throw Problem("This account changed. Check the account list again.")
        }
        try await disconnect(profile.id)
    }

    func disconnect(_ slot: AccountSlot) async throws {
        guard signingOut.insert(slot).inserted else { throw Problem.login }
        defer { signingOut.remove(slot) }
        generations[slot] = UUID()
        if authorization?.slot == slot { authorization = nil }
        if retryRegistration?.slot == slot { retryRegistration = nil }
        var record = try load(slot)
        if record.pendingRevocation == nil {
            let secret = record.tokens?.refreshToken ?? record.revocationOnly
            let uncertain = record.rotation
            record.clearSession()
            record.rotation = uncertain
            record.pendingRevocation = secret
            try save(record)
        }
        if let task = renewals[slot], case .success(let replacement?) = await task.result,
            !replacement.isEmpty
        {
            record.rotation = nil
            record.pendingRevocation = replacement
            // A temporary Keychain failure must not prevent remote revocation.
            // The final credential cleanup below still requires a successful write.
            try? save(record)
        }
        guard let secret = record.pendingRevocation else { return }
        let confirmed: Bool
        do {
            guard let client = record.client else { throw Problem.invalid }
            try await endSession(client: client, secret: secret)
            // An already-invalid predecessor also returns HTTP 200.
            confirmed = record.rotation == nil
        } catch {
            confirmed = false
        }
        record.pendingRevocation = nil
        record.rotation = nil
        try save(record)
        if !confirmed { throw Problem.unconfirmedSignOut }
        #if targetEnvironment(simulator)
            SessionMilestone.revocationConfirmed.record()
        #endif
    }

    private func endSession(client: String, secret: String) async throws {
        for attempt in 0...2 {
            do {
                try await revoke(client, secret)
                return
            } catch let error as URLError where attempt < 2 && error.code != .cancelled {
                try await delay(attempt == 0 ? 500_000_000 : 1_500_000_000)
            }
        }
    }
}

/// Safari may finish before or after the exchange. Deliver once the sheet has
/// closed, and ignore events from an older browser or an accepted callback.
struct SignInPresentation {
    enum Event { case cancel, loadFailed }
    typealias Outcome = Result<String, Error>
    private enum Phase {
        case absent
        case preparing(UUID)
        case waiting(UUID)
        case returning
        case completed(Outcome)
    }
    private var phase: Phase = .absent

    mutating func begin(_ id: UUID) { phase = .preparing(id) }

    func awaitingCallback(_ id: UUID) -> Bool {
        switch phase {
        case .preparing(id), .waiting(id): true
        default: false
        }
    }

    mutating func present(_ id: UUID) { phase = .waiting(id) }

    mutating func failure(_ event: Event, for id: UUID) -> Error? {
        guard case .waiting(id) = phase else { return nil }
        switch event {
        case .cancel:
            // Safari's Done action is terminal. Cancellation needs no alert
            // or account transition, so it can finish before sheet teardown.
            phase = .absent
            return CancellationError()
        case .loadFailed:
            return Problem(
                "Safari couldn’t open ChatGPT. Check your connection and try again. Your draft is saved.")
        }
    }

    mutating func receivedCallback() { phase = .returning }

    mutating func complete(_ result: Outcome) -> Outcome? {
        switch phase {
        case .absent, .preparing:
            phase = .absent
            return result
        case .waiting, .returning, .completed:
            phase = .completed(result)
            return nil
        }
    }

    enum Dismissal {
        case cancel
        case deliver(Outcome)
        case none
    }

    mutating func dismissed() -> Dismissal {
        // A delayed sheet teardown cannot consume a newer listener's deadline.
        if case .preparing = phase { return .none }
        defer { phase = .absent }
        switch phase {
        case .absent, .preparing, .returning: return .none
        case .waiting: return .cancel
        case .completed(let result): return .deliver(result)
        }
    }
}

#if targetEnvironment(simulator) || !os(iOS)
    /// Private simulator launcher only. Never accept arbitrary labels or payloads.
    enum SessionMilestone: String, CaseIterable {
        case browserClosed = "browser-closed"
        case cancelledDraft = "cancelled-draft"
        case callback
        case identityOnly = "identity-only"
        case planGranted = "plan-granted"
        case modelsUnavailable = "models-unavailable"
        case modelsLoaded = "models-loaded"
        case planConnected = "plan-connected"
        case sessionRenewed = "session-renewed"
        case textDelta = "text-delta"
        case answerComplete = "answer-complete"
        case clockRoundTrip = "clock-round-trip"
        case twoToolRoundTrip = "two-tool-round-trip"
        case pairResponding = "pair-responding"
        case pairRestored = "pair-restored"
        case steeringRestored = "steering-restored"
        case answerRestored = "answer-restored"
        case revisionRestored = "revision-restored"
        case evidenceRestored = "evidence-restored"
        case investigationRestored = "investigation-restored"
        case revocationConfirmed = "revocation-confirmed"

        func record(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            root: URL = FileManager.default.temporaryDirectory
        ) {
            #if DEBUG
                guard !arguments.contains("--fake-responses") else { return }
            #endif
            guard let flag = arguments.firstIndex(of: "--verify-session"), flag + 1 < arguments.count,
                let run = UUID(uuidString: arguments[flag + 1])
            else { return }
            let folder = root.appendingPathComponent("blot-check-" + run.uuidString, isDirectory: true)
            // Only the launcher creates this folder. Removing it ends observation.
            try? Data().write(to: folder.appendingPathComponent(rawValue), options: .withoutOverwriting)
        }
    }

    extension Turn {
        fileprivate var isObservedPair: Bool {
            workers.count == 2 && workers[0].id != workers[1].id
                && workers.allSatisfy { $0.responseStarted != nil && !$0.isWebSearch }
        }
    }

    /// Private observation for one launch. Keep local IDs in memory only.
    struct SteeringCheck {
        let owner: UUID?
        let channel: UUID
        let turn: UUID
        let generations: [UUID: UUID]

        init?(before: Channel, after: Channel, changed: Worker, owner: UUID?) {
            guard before.id == after.id,
                let original = before.turns.first(where: { $0.workers.contains { $0.id == changed.id } }),
                original.isObservedPair, original.workers.allSatisfy({ $0.phase == .running }),
                let prior = original.workers.first(where: { $0.id == changed.id }),
                let sibling = original.workers.first(where: { $0.id != changed.id }),
                let saved = after.turns.first(where: { $0.id == original.id }),
                saved.workers.count == 2, saved.workers.contains(sibling),
                let replacement = saved.workers.first(where: { $0.id == changed.id }),
                replacement.generation == changed.generation, replacement.generation != prior.generation,
                replacement.phase == .running, replacement.responseStarted == nil,
                replacement.instructions.count == prior.instructions.count + 1,
                replacement.instructions.starts(with: prior.instructions)
            else { return nil }
            self.owner = owner
            channel = before.id
            turn = original.id
            generations = [replacement.id: replacement.generation, sibling.id: sibling.generation]
        }

        func matches(_ saved: Turn, in channel: UUID, owner: UUID?) -> Bool {
            self.owner == owner && self.channel == channel && turn == saved.id && saved.isObservedPair
                && saved.workers.allSatisfy { generations[$0.id] == $0.generation }
        }
    }

    extension SessionMilestone {
        // Observe both start receipts while the original pair is still running.
        // Two finished replies alone cannot establish that their work overlapped.
        static func verifyOverlap(
            started: Worker, in channel: UUID, state: Workspace,
            arguments: [String] = ProcessInfo.processInfo.arguments,
            root: URL = FileManager.default.temporaryDirectory
        ) {
            guard arguments.contains("--verify-session"),
                let turn = state.channels.first(where: { $0.id == channel })?.turns.first(where: {
                    $0.workers.contains { $0.id == started.id && $0.generation == started.generation }
                }),
                turn.isObservedPair, turn.workers.allSatisfy({ $0.phase == .running })
            else { return }
            pairResponding.record(arguments: arguments, root: root)
        }

        /// Read the committed pages through the same serialized archive as the writer.
        /// Never export a worker identifier, the answer, a source or a comparison digest.
        static func verifyAnswer(
            started: Worker, in channel: UUID, state: Workspace, archive: Archive,
            steering: SteeringCheck? = nil, otherDrafts: [DraftToSave] = [],
            arguments: [String] = ProcessInfo.processInfo.arguments,
            root: URL = FileManager.default.temporaryDirectory
        ) {
            guard let flag = arguments.firstIndex(of: "--verify-session"), flag + 1 < arguments.count,
                let run = UUID(uuidString: arguments[flag + 1]),
                FileManager.default.fileExists(
                    atPath: root.appendingPathComponent("blot-check-" + run.uuidString).path),
                let turn = state.channels.first(where: { $0.id == channel })?.turns.first(where: {
                    $0.workers.contains { $0.id == started.id }
                }),
                let finished = turn.workers.first(where: { $0.id == started.id }),
                finished.generation == started.generation, finished.responseStarted != nil,
                finished.phase == .finished, !finished.answer.isEmpty, !finished.isWebSearch,
                let restored = try? archive.load(allowNew: false), restored.owner == state.owner,
                let saved = restored.channels.first(where: { $0.id == channel })?.turns.first(where: {
                    $0.id == turn.id
                }),
                saved.workers.first(where: { $0.id == started.id }) == finished
            else { return }
            if turn.isObservedPair, saved == turn,
                turn.workers.allSatisfy({ $0.phase == .finished && !$0.answer.isEmpty })
            {
                pairRestored.record(arguments: arguments, root: root)
                if steering?.matches(saved, in: channel, owner: state.owner) == true {
                    steeringRestored.record(arguments: arguments, root: root)
                }
            }
            answerRestored.record(arguments: arguments, root: root)
            if finished.instructions.count > 1 {
                revisionRestored.record(arguments: arguments, root: root)
            }
            if finished.repo != nil && !finished.evidence.isEmpty {
                evidenceRestored.record(arguments: arguments, root: root)
                // Require the original request selection, a matching reference and
                // a switch to a different, already drafted channel during this run.
                guard started.repo == finished.repo, !started.coverage.isEmpty,
                    started.coverage == finished.coverage, started.evidence == finished.evidence,
                    finished.requestWithheld != true, state.selected != channel,
                    restored.selected == state.selected,
                    let draft = otherDrafts.first(where: { $0.channel == state.selected }),
                    state.channels.first(where: { $0.id == state.selected })?.draftToSave(owner: state.owner)
                        == draft,
                    restored.channels.first(where: { $0.id == restored.selected })?.draftToSave(
                        owner: restored.owner) == draft
                else { return }
                let references = finished.citations(in: finished.answer)
                guard references.unmatched.isEmpty, !references.destinations.isEmpty else { return }
                investigationRestored.record(arguments: arguments, root: root)
            }
        }
    }
#endif

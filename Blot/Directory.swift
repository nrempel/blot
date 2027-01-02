import Foundation

/// One reviewed remote server from the bundled list. Nothing here is a
/// credential, and nothing is contacted until the person taps Connect.
struct ServerListing: Codable, Equatable, Identifiable {
    /// Only sign-in the existing planner can run. Anything else fails to load.
    enum Auth: String, Codable {
        case oauth

        var label: String { "Sign in with your account in the browser" }
    }

    let id: String
    let name: String
    let publisher: String
    let endpoint: URL
    let reads: [String]
    /// How reading is kept to reading on this server, in plain words.
    let boundary: String
    let auth: Auth
    /// The only data permissions Blot may ask this server for.
    let scopes: [String]
    let docs: URL
    /// The day the entry was last checked against the publisher’s docs.
    let reviewed: String
    /// Lowercase phrases in a draft that suggest this server.
    let hints: [String]

    private static func plain(_ text: String, upTo limit: Int) -> Bool {
        !text.isEmpty && text.count <= limit && text == text.trimmingCharacters(in: .whitespacesAndNewlines)
            && text.unicodeScalars.allSatisfy {
                $0.value >= 0x20 && $0.value != 0x7F && !$0.properties.isDefaultIgnorableCodePoint
                    && !$0.properties.isBidiControl
            }
    }

    var valid: Bool {
        let day = reviewed.split(separator: "-", omittingEmptySubsequences: false)
        return (1...24).contains(id.count) && id.allSatisfy { $0.isASCII && $0.isLowercase }
            && Self.plain(name, upTo: 40) && Self.plain(publisher, upTo: 60)
            && Self.plain(boundary, upTo: 160)
            && ConnectorEntry.safe(endpoint) && ConnectorEntry.safe(docs)
            && (1...4).contains(reads.count) && reads.allSatisfy { Self.plain($0, upTo: 120) }
            && (1...8).contains(scopes.count) && Set(scopes).count == scopes.count
            && scopes.allSatisfy { OAuthText.scope($0) && OAuthScope.readOnly($0) }
            && day.map(\.count) == [4, 2, 2] && day.allSatisfy { $0.allSatisfy(\.isNumber) }
            && hints.count <= 12
            && hints.allSatisfy { Self.plain($0, upTo: 40) && $0 == $0.lowercased() && $0.count >= 4 }
    }

    /// The planner’s request cut down to what was reviewed: this entry’s
    /// read-only permissions and sign-in plumbing. A server that no longer
    /// offers any of them is refused instead of being asked for more.
    func narrow(_ plan: OAuthPlan) throws -> OAuthPlan {
        guard plan.endpoint == endpoint else { throw OAuthFailure.listing }
        let kept = plan.scopes.filter { scopes.contains($0) || OAuthScope.neutral($0) }
        let narrowed = OAuthPlan(
            endpoint: plan.endpoint, resource: plan.resource, issuer: plan.issuer, scopes: kept,
            registration: plan.registration, redirect: plan.redirect)
        guard kept.contains(where: scopes.contains), narrowed.unconfirmed.isEmpty else {
            throw OAuthFailure.listing
        }
        return narrowed
    }
}

/// The short list shipped with the app. It is read from the bundle, never
/// fetched, and loads whole or not at all.
struct ServerDirectory: Equatable {
    let listings: [ServerListing]

    static let empty = ServerDirectory(listings: [])

    private init(listings: [ServerListing]) { self.listings = listings }

    init(_ data: Data) throws {
        let found = try JSONDecoder().decode([ServerListing].self, from: data)
        guard (1...12).contains(found.count), found.allSatisfy(\.valid),
            Set(found.map(\.id)).count == found.count, Set(found.map(\.endpoint)).count == found.count
        else { throw OAuthFailure.listing }
        listings = found
    }

    static let bundled: ServerDirectory = {
        guard let place = Bundle.main.url(forResource: "Directory", withExtension: "json"),
            let data = try? Data(contentsOf: place), let directory = try? ServerDirectory(data)
        else { return .empty }
        return directory
    }()

    func listing(at endpoint: URL) -> ServerListing? { listings.first { $0.endpoint == endpoint } }

    /// The one listed server a draft plainly asks about, unless this
    /// channel already reads from it. Matching happens on the phone.
    /// Not shown anywhere until conversations can read from these servers.
    func offer(for draft: String, bound: [ChannelConnection]) -> ServerListing? {
        // Words keep inner dots so a host reads as one word. Sentence
        // punctuation ends a phrase, so a hint never spans two sentences.
        var words: [String] = []
        var text = " "
        for piece in draft.lowercased().split(whereSeparator: \.isWhitespace) {
            var word = ""
            for mark in piece + " " {
                if mark.isLetter || mark.isNumber || mark == "." {
                    word.append(mark)
                    continue
                }
                let plain = word.trimmingCharacters(in: CharacterSet(charactersIn: "."))
                if !plain.isEmpty {
                    words.append(plain)
                    text += plain + " "
                }
                if plain != word || ",;:!?".contains(mark) { text += "| " }
                word = ""
            }
        }
        let named = listings.filter { listing in
            listing.hints.contains { hint in
                hint.contains(".")
                    ? words.contains { $0 == hint || $0.hasSuffix("." + hint) }
                    : text.contains(" " + hint + " ")
            }
        }
        guard named.count == 1, let listing = named.first,
            !bound.contains(where: { $0.endpoint == listing.endpoint })
        else { return nil }
        return listing
    }
}

/// A channel’s reference to one signed-in account. Not a credential: the
/// sign-in stays in Keychain under this identifier.
struct ChannelConnection: Codable, Equatable, Identifiable {
    let id: UUID
    let endpoint: URL
}

extension Channel {
    func reads(from account: UUID) -> Bool { connections?.contains { $0.id == account } == true }

    mutating func bind(_ account: UUID, at endpoint: URL) {
        guard !reads(from: account) else { return }
        connections = (connections ?? []) + [ChannelConnection(id: account, endpoint: endpoint)]
    }

    mutating func unbind(_ account: UUID) {
        connections?.removeAll { $0.id == account }
        if connections?.isEmpty == true { connections = nil }
    }
}

extension Store {
    /// Lets one channel read from one signed-in account. Nothing is shared
    /// with other channels, and no other account stands in for a missing one.
    func bindConnection(_ account: UUID, at endpoint: URL, to channel: UUID) {
        guard let index = state.channels.firstIndex(where: { $0.id == channel }) else { return }
        state.channels[index].bind(account, at: endpoint)
        save()
    }

    /// Removes the reference from one channel, or from all when the account is gone.
    func unbindConnection(_ account: UUID, from channel: UUID?) {
        for index in state.channels.indices where channel == nil || state.channels[index].id == channel {
            state.channels[index].unbind(account)
        }
        save()
    }

    /// Drops references to accounts that no longer exist on this iPhone.
    func keepConnections(_ accounts: Set<UUID>) {
        var changed = false
        for index in state.channels.indices {
            for stale in state.channels[index].connections ?? [] where !accounts.contains(stale.id) {
                state.channels[index].unbind(stale.id)
                changed = true
            }
        }
        if changed { save() }
    }
}

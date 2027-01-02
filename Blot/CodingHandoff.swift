import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What a read-only check last saw of work that continues on the service after a request.
/// A failure is never ready, and ready always carries a link that was confirmed.
struct WriteProgress: Codable, Equatable {
    enum Status: String, Codable {
        case working, needsYou, paused, ready, stopped

        var label: String {
            switch self {
            case .working: "Working"
            case .needsYou: "Needs you"
            case .paused: "Paused"
            case .ready: "Ready"
            case .stopped: "Stopped"
            }
        }
    }

    var status: Status
    var detail: String
    /// The result, such as a pull request. Only a link inside the approved destination is kept.
    var evidence: URL?
    var checked: Date

    /// Nothing more will change, so nothing more is asked of the service.
    var settled: Bool { status == .ready || status == .stopped }
}

/// An adapter whose request starts work that finishes later.
protocol WriteTracking {
    /// Reads only. Never sends the request again.
    func progress(
        _ sealed: WriteProposal.Sealed, receipt: URL, lease: WriteLease, transport: WriteTransport
    ) async throws -> WriteProgress
}

/// A write-capable connection that can say which account would act. No build provides one yet.
@MainActor protocol WriteAccounts: AnyObject {
    func account(provider: String, destination: String) -> WriteProposal.Identity?
}

/// Hand a repository task to a coding agent the person already pays for.
/// See docs/research/coding-handoff.md for what is documented and what is unverified.
enum CodingHandoff {
    /// The only destination. Shown on the card and fixed in the request.
    static let agent = "GitHub Copilot cloud agent"
    static let adapter = "github.copilot-task"
    /// Blot's own bound. GitHub documents no limit for the prompt.
    static let maxTask = 16_000
    private static let api = "https://api.github.com"
    private static let maxCandidates = 10

    static func destination(_ repo: String) -> String { "agent-tasks:" + repo }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// A task page inside the approved repository. Returns the task ID.
    static func task(_ url: URL, in repo: String) -> String? {
        guard url.scheme == "https", url.host == "github.com", url.user == nil, url.port == nil,
            url.query == nil, url.fragment == nil
        else { return nil }
        let path = url.path.split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(
            String.init)
        guard path.count == 5, (path[0] + "/" + path[1]).caseInsensitiveCompare(repo) == .orderedSame,
            path[2] == "copilot", path[3] == "tasks", identifier(path[4])
        else { return nil }
        return path[4]
    }

    private static func identifier(_ text: String) -> Bool {
        let allowed = CharacterSet(
            charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-")
        return (1...64).contains(text.count) && text.unicodeScalars.allSatisfy(allowed.contains)
    }

    /// Start a task with the documented agent tasks API, then follow it with reads.
    struct CopilotTask: WriteAdapter, WriteTracking {
        let id = CodingHandoff.adapter
        let title = "Hand off to coding agent"
        let action = "Hand off"
        let done = "Handed to Copilot"
        let targetFields = [
            WriteField(key: "agent", label: "To"), WriteField(key: "repo", label: "Repository"),
            WriteField(key: "base", label: "Branch"),
        ]
        let contentFields = [WriteField(key: "prompt", label: "Task", multiline: true)]

        func validate(target: [String: String], content: [String: String]) throws {
            guard target["agent"] == agent else { throw WriteProblem("Blot can only hand off to \(agent).") }
            _ = try GitHubWrite.repository(target)
            _ = try GitHubWrite.branch(target["base"])
            let prompt = content["prompt"] ?? ""
            guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw WriteProblem("Describe the task first.")
            }
            guard prompt.count <= maxTask else { throw WriteProblem("Shorten the task.") }
        }

        func destination(_ target: [String: String]) -> String {
            CodingHandoff.destination(target["repo"] ?? "")
        }

        func effect(target: [String: String], identity: WriteProposal.Identity) -> String {
            "Starts a Copilot task in \(target["repo"] ?? "") as \(identity.login). Copilot works from"
                + " \(target["base"] ?? "") on its own branch and opens a pull request for review. GitHub"
                + " bills \(identity.login)’s Copilot plan and compute allowance. Blot merges nothing."
        }

        func request(_ sealed: WriteProposal.Sealed, lease: WriteLease) throws -> URLRequest {
            try validate(target: sealed.target, content: sealed.content)
            let repo = try GitHubWrite.repository(sealed.target)
            return try GitHubWrite.prepared(
                URL(string: "\(api)/agents/repos/\(repo)/tasks")!, lease: lease,
                body: [
                    "prompt": sealed.content["prompt"] ?? "", "base_ref": sealed.target["base"] ?? "",
                    "create_pull_request": true,
                ])
        }

        func outcome(_ sealed: WriteProposal.Sealed, status: Int, body: Data) -> WriteOutcome {
            let repo = sealed.target["repo"] ?? ""
            let login = sealed.identity.login
            switch status {
            case 201:
                if let json = object(body), let id = json["id"] as? String,
                    let link = (json["html_url"] as? String).flatMap(URL.init(string:)),
                    task(link, in: repo) == id
                {
                    return .confirmed(link)
                }
                return .unknown("GitHub answered without a usable task link. It may have started.")
            case 408, 500...599, 200...299:
                return .unknown("GitHub didn’t confirm the task. It may have started.")
            case 401: return .refused("GitHub no longer accepts \(login)’s access. Nothing was sent.")
            case 403:
                return .refused(
                    "GitHub refused this for \(login). Copilot cloud agent may be off for this plan,"
                        + " organization or repository. Nothing was sent.")
            case 404: return .refused("\(login) can’t start a task in \(repo). Nothing was sent.")
            case 400, 422: return .refused("GitHub rejected this task as invalid. Nothing was sent.")
            case 429: return .refused("GitHub limited requests. Nothing was sent.")
            default: return .refused("GitHub declined the request. Nothing was sent.")
            }
        }

        private func read(_ url: URL, lease: WriteLease, transport: WriteTransport) async throws
            -> (Int, Data)
        {
            let (data, response) = try await transport.send(try GitHubWrite.prepared(url, lease: lease))
            return (response.statusCode, data)
        }

        private func sessions(_ json: [String: Any]) -> [[String: Any]] {
            json["sessions"] as? [[String: Any]] ?? []
        }

        /// Recent tasks in the approved repository, then each one read for its prompt and branch.
        func find(
            _ sealed: WriteProposal.Sealed, attempt: WriteAttempt, lease: WriteLease,
            transport: WriteTransport
        ) async throws -> WriteSearch {
            let repo = try GitHubWrite.repository(sealed.target)
            let unavailable = WriteProblem("GitHub couldn’t be checked right now. Nothing was sent again.")
            let tasks = "\(api)/agents/repos/\(repo)/tasks"
            // The phone's clock never filters results. Without GitHub's time of sending, one small
            // read first asks GitHub what time it is.
            let earliest: Date
            if attempt.placed != nil {
                earliest = try GitHubWrite.attempted(attempt, clock: attempt.now)
            } else {
                var first = URLComponents(string: tasks)!
                first.queryItems = [URLQueryItem(name: "per_page", value: "1")]
                let (data, response) = try await transport.send(
                    try GitHubWrite.prepared(first.url!, lease: lease))
                guard response.statusCode == 200, object(data) != nil,
                    let clock = response.value(forHTTPHeaderField: "Date").flatMap(GitHubWrite.httpDate)
                else { throw unavailable }
                earliest = try GitHubWrite.attempted(attempt, clock: clock)
            }
            var parts = URLComponents(string: tasks)!
            parts.queryItems = [
                URLQueryItem(name: "since", value: ISO8601DateFormatter().string(from: earliest)),
                URLQueryItem(name: "sort", value: "created_at"),
                URLQueryItem(name: "direction", value: "desc"),
                URLQueryItem(name: "per_page", value: "100"),
            ]
            let (status, data) = try await read(parts.url!, lease: lease, transport: transport)
            guard status == 200, let list = object(data)?["tasks"] as? [[String: Any]] else {
                throw unavailable
            }
            let recent = list.compactMap { row -> String? in
                guard let id = row["id"] as? String, identifier(id),
                    let created = (row["created_at"] as? String).flatMap({
                        ISO8601DateFormatter().date(from: $0)
                    }), created >= earliest
                else { return nil }
                return id
            }
            guard list.count < 100, recent.count <= maxCandidates else {
                throw WriteProblem("Too many recent tasks to check here. Open GitHub to confirm.")
            }
            let wanted = GitHubWrite.normalized(sealed.content["prompt"] ?? "")
            // Only one task with this exact prompt and branch, started since the attempt began, is the
            // result. Anything else stays unknown for a person to check.
            var matches = [URL]()
            for id in recent {
                let url = URL(string: "\(tasks)/\(id)")!
                let (status, data) = try await read(url, lease: lease, transport: transport)
                if status == 404 { continue }
                guard status == 200, let json = object(data) else { throw unavailable }
                guard let link = (json["html_url"] as? String).flatMap(URL.init(string:)),
                    task(link, in: repo) == id,
                    sessions(json).contains(where: {
                        ($0["prompt"] as? String).map(GitHubWrite.normalized) == wanted
                            && $0["base_ref"] as? String == sealed.target["base"]
                    })
                else { continue }
                matches.append(link)
            }
            if matches.count == 1 { return .found(matches[0]) }
            return .unclear(
                matches.isEmpty
                    ? "Blot found no matching task. Check GitHub before trying again."
                    : "More than one task matches. Check GitHub before trying again.",
                URL(string: "https://github.com/\(repo)/copilot/tasks")!)
        }

        func progress(
            _ sealed: WriteProposal.Sealed, receipt: URL, lease: WriteLease, transport: WriteTransport
        ) async throws -> WriteProgress {
            let repo = try GitHubWrite.repository(sealed.target)
            let unavailable = WriteProblem("Couldn’t check right now. The task continues on GitHub.")
            guard let id = task(receipt, in: repo) else { throw unavailable }
            let (status, data) = try await read(
                URL(string: "\(api)/agents/repos/\(repo)/tasks/\(id)")!, lease: lease, transport: transport)
            func result(_ status: WriteProgress.Status, _ detail: String, _ evidence: URL? = nil)
                -> WriteProgress
            { WriteProgress(status: status, detail: detail, evidence: evidence, checked: .now) }
            switch status {
            case 200: break
            case 401, 403:
                throw WriteProblem("GitHub refused the check for \(sealed.identity.login). Open the task.")
            case 404: return result(.paused, "GitHub no longer shows this task. Open GitHub to look.")
            default: throw unavailable
            }
            guard let json = object(data), json["id"] as? String == id, let state = json["state"] as? String
            else { throw unavailable }
            let artifacts = json["artifacts"] as? [[String: Any]] ?? []
            let pull = artifacts.first { $0["type"] as? String == "pull" }
                .flatMap { ($0["data"] as? [String: Any])?["id"] as? NSNumber }?.int64Value
            var link: URL?
            if let pull {
                let named = artifacts.compactMap { ($0["data"] as? [String: Any])?["head_ref"] as? String }
                let heads = sessions(json).reversed().compactMap { $0["head_ref"] as? String } + named
                link = try await pullRequest(
                    pull, heads: heads, repo: repo, lease: lease, transport: transport)
            }
            switch state {
            case "queued": return result(.working, "Queued for Copilot.", link)
            case "in_progress": return result(.working, "Copilot is working.", link)
            case "waiting_for_user":
                return result(.needsYou, "Copilot is waiting for your answer on GitHub.", link)
            case "idle": return result(.paused, "Copilot is idle. Open the task to continue.", link)
            case "completed":
                if let link { return result(.ready, "Copilot finished. Review the pull request.", link) }
                return result(
                    .needsYou,
                    pull == nil
                        ? "Copilot finished without reporting a pull request. Open the task."
                        : "Copilot finished, but Blot couldn’t confirm its pull request. Open the task.")
            case "failed": return result(.stopped, "Copilot’s task failed. Nothing is ready.", link)
            case "timed_out": return result(.stopped, "Copilot’s task timed out. Nothing is ready.", link)
            case "cancelled": return result(.stopped, "The task was cancelled.", link)
            default:
                return result(.paused, "GitHub reported a status Blot doesn’t know. Open the task.", link)
            }
        }

        /// A task names its pull request by ID only. Find the link among pulls from its own branches.
        private func pullRequest(
            _ id: Int64, heads: [String], repo: String, lease: WriteLease, transport: WriteTransport
        ) async throws -> URL? {
            let owner = repo.split(separator: "/")[0]
            var seen = Set<String>()
            for head in heads where seen.insert(head).inserted && seen.count <= 3 {
                // Names come from the service. Use only ones that are plain branch names.
                guard (try? GitHubWrite.branch(head)) != nil else { continue }
                var parts = URLComponents(string: "\(api)/repos/\(repo)/pulls")!
                parts.queryItems = [
                    URLQueryItem(name: "state", value: "all"),
                    URLQueryItem(name: "head", value: "\(owner):\(head)"),
                    URLQueryItem(name: "per_page", value: "100"),
                ]
                let (status, data) = try await read(parts.url!, lease: lease, transport: transport)
                guard status == 200,
                    let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]]
                else { continue }
                for row in rows where (row["id"] as? NSNumber)?.int64Value == id {
                    if let url = (row["html_url"] as? String).flatMap(URL.init(string:)),
                        GitHubWrite.link(url, in: repo, kinds: ["pull"])
                    {
                        return url
                    }
                }
            }
            return nil
        }
    }
}

extension WriteDesk {
    /// Whether this build holds both the adapter and a connection for this decision.
    func sends(_ proposal: WriteProposal) -> Bool { capability?.adapters[proposal.adapter] != nil }

    /// The account that would hand off from this channel. Nil in every build without a write connection.
    func handoffAccount(for channel: Channel) -> WriteProposal.Identity? {
        guard let capability, capability.adapters[CodingHandoff.adapter] != nil, let repo = channel.repo,
            channel.archived != true
        else { return nil }
        return (capability.authorizer as? WriteAccounts)?.account(
            provider: GitHubWrite.provider, destination: CodingHandoff.destination(repo))
    }

    /// A decision to review. Nothing is sent and nothing is saved here.
    func handoff(from channel: Channel, base: String, task: String) throws -> WriteProposal {
        guard let identity = handoffAccount(for: channel), let repo = channel.repo,
            let adapter = capability?.adapters[CodingHandoff.adapter]
        else {
            throw WriteProblem("This build can’t hand off. It needs a separate connection with write access.")
        }
        let target = ["agent": CodingHandoff.agent, "repo": repo, "base": base]
        let content = ["prompt": task]
        try adapter.validate(target: target, content: content)
        return WriteProposal(
            channel: channel.id, adapter: adapter.id, identity: identity, target: target, content: content)
    }

    /// Whether a look at the service could still change what the card says.
    func follows(_ proposal: WriteProposal) -> Bool {
        proposal.phase == .completed && proposal.receipt != nil && proposal.progress?.settled != true
            && capability?.adapters[proposal.adapter] is WriteTracking
    }

    /// The most hand-offs looked at when Blot comes forward.
    static let foregroundLooks = 10

    /// One look at each unfinished hand-off when Blot comes to the foreground. Reads only.
    /// Settled, unsent and unconfirmed decisions are left alone, as are archived channels.
    func trackUnfinished() async {
        let open = read().channels.filter { $0.archived != true }.flatMap { $0.writes ?? [] }
            .filter(follows).sorted { $0.updated > $1.updated }.prefix(Self.foregroundLooks)
        for item in open { await track(item.id) }
    }

    /// Ask the service how the work is going. Reads only, with access checked again first.
    func track(_ id: UUID) async {
        guard !busy.contains(id), let current = proposal(id), follows(current), let seal = current.sealed,
            let receipt = current.receipt, let capability,
            let adapter = capability.adapters[seal.adapter], let tracker = adapter as? WriteTracking
        else { return }
        busy.insert(id)
        defer { busy.remove(id) }
        let destination = adapter.destination(seal.target)
        let lease = await capability.authorizer.writeLease(for: seal.identity, destination: destination)
        var next: WriteProgress
        if let lease, lease.covers(seal.identity, destination: destination) {
            do {
                next = try await tracker.progress(
                    seal, receipt: receipt.url, lease: lease, transport: capability.transport)
            } catch {
                next = WriteProgress(
                    status: .paused,
                    detail: (error as? WriteProblem)?.message
                        ?? "Couldn’t check right now. The task continues on GitHub.",
                    evidence: current.progress?.evidence, checked: now())
            }
        } else {
            next = WriteProgress(
                status: .paused,
                detail:
                    "Reconnect \(seal.identity.login) to check. The task continues on \(seal.identity.provider).",
                evidence: current.progress?.evidence, checked: now())
        }
        next.checked = now()
        change(id) {
            guard $0.phase == .completed, $0.sealed?.operation == seal.operation, $0.progress?.settled != true
            else { return }
            $0.progress = next
            $0.updated = self.now()
        }
        _ = persist()
    }
}

extension Workspace {
    /// Add a decision to its channel. Returns false when the channel is gone.
    @discardableResult mutating func addWrite(_ proposal: WriteProposal) -> Bool {
        guard let index = channels.firstIndex(where: { $0.id == proposal.channel }) else { return false }
        channels[index].writes = (channels[index].writes ?? []) + [proposal]
        return true
    }
}

#if DEBUG
    extension CodingHandoff {
        /// A stand-in for the fictional tour. It holds no credential and reaches no service.
        @MainActor static func tour(_ arguments: [String]) -> WriteCapability? {
            guard !arguments.contains("--write-off") else { return nil }
            return WriteCapability(
                authorizer: TourAccess(), transport: TourWire(), adapters: GitHubWrite.all + [CopilotTask()])
        }

        @MainActor private final class TourAccess: WriteAuthorizer, WriteAccounts {
            private let me = WriteProposal.Identity(
                account: UUID(), provider: "GitHub", login: "finn-example")

            func account(provider: String, destination: String) -> WriteProposal.Identity? {
                provider == me.provider ? me : nil
            }

            func writeLease(for identity: WriteProposal.Identity, destination: String) async -> WriteLease? {
                WriteLease(identity: identity, destinations: [destination], secret: WriteSecret("fictional"))
            }
        }

        /// Answers from memory: working on the first look, finished with a pull request on the second.
        private final class TourWire: WriteTransport, @unchecked Sendable {
            private let lock = NSLock()
            private var looks = 0

            func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
                try await Task.sleep(for: .milliseconds(600))
                let path = request.url?.path ?? ""
                let page = "https://github.com/example-studio/checkout/copilot/tasks/demo-task"
                var body = #"{"id":"demo-task","html_url":""# + page + #"","state":"queued","artifacts":[]}"#
                var status = 201
                if request.httpMethod != "POST" {
                    status = 200
                    if path.hasSuffix("/pulls") {
                        body = #"[{"id":42,"html_url":"https://github.com/example-studio/checkout/pull/8"}]"#
                    } else {
                        let finished = lock.withLock {
                            looks += 1
                            return looks > 1
                        }
                        body =
                            #"{"id":"demo-task","html_url":""# + page + #"","state":""#
                            + (finished ? "completed" : "in_progress")
                            + #"","artifacts":["#
                            + (finished ? #"{"provider":"github","type":"pull","data":{"id":42}}"# : "")
                            + #"],"sessions":[{"head_ref":"copilot/trial-label","base_ref":"main"}]}"#
                    }
                }
                return (
                    Data(body.utf8),
                    HTTPURLResponse(
                        url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
                )
            }
        }
    }

    extension Workspace {
        /// A fictional channel that follows a repository, ready for a hand-off.
        static var handoffExample: Workspace {
            let ask = "Why does starting a trial take two taps?"
            var studio = Channel(name: "Studio", pinned: true)
            studio.repo = "example-studio/checkout"
            studio.turns = [
                Turn(
                    prompt: ask,
                    workers: [
                        Worker(
                            title: "Trial label", instructions: [ask], phase: .finished,
                            answer: "A confirmation step was added before the trial starts."
                                + " Restoring the one-tap label is a small change in Checkout.swift.")
                    ])
            ]
            var result = Workspace()
            result.channels.append(studio)
            result.open(studio.id)
            return result
        }
    }
#endif

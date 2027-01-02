import Foundation

struct WorkStatus: Equatable {
    let word: InkStatus
    let fact: String
    let lastConfirmed: Date?
    let age: String?
    let isStopping: Bool

    var statusLine: String {
        ([word.label, fact].filter { !$0.isEmpty } + (age.map { [$0] } ?? [])).joined(separator: " · ")
    }

    func voiceOverLabel(assignment: String, action: String) -> String {
        ([assignment, word.label, fact].filter { !$0.isEmpty } + (age.map { [$0] } ?? []) + [action])
            .joined(separator: ", ")
    }

    static func resolve(
        phase: InkStatus.Phase, fact: String, lastConfirmed: Date?, now: Date = .now,
        hasEvidence: Bool, needsChoice: Bool = false, failed: Bool = false, isStopping: Bool = false,
        onRequest: Bool = false
    ) -> Self {
        let stopping = phase == .running && isStopping
        let word: InkStatus
        switch phase {
        case .running: word = .working
        case .blocked: word = .needsYou
        case .paused: word = needsChoice ? .needsYou : .paused
        case .finished, .partial:
            word = InkStatus.resolve(
                phase: phase, hasEvidence: hasEvidence, needsChoice: needsChoice, failed: failed)
        case .stopped, .closed: word = .stopped
        }
        let detail = fact.trimmingCharacters(in: .whitespacesAndNewlines)
        let visibleFact: String
        if stopping {
            visibleFact = "Stopping…"
        } else if onRequest {
            visibleFact = detail.isEmpty ? "You stopped this" : detail
        } else if word == .stopped && (failed || detail.isEmpty) {
            visibleFact = "Couldn't finish"
        } else {
            visibleFact = detail.isEmpty ? "No details reported" : detail
        }
        return Self(
            word: word, fact: visibleFact,
            lastConfirmed: lastConfirmed,
            age: lastConfirmed.map { InkWetness.ageLabel(now.timeIntervalSince($0)) }, isStopping: stopping)
    }

    private init(word: InkStatus, fact: String, lastConfirmed: Date?, age: String?, isStopping: Bool) {
        self.word = word
        self.fact = fact
        self.lastConfirmed = lastConfirmed
        self.age = age
        self.isStopping = isStopping
    }

    init(worker: Worker, now: Date = .now, isStopping: Bool = false, canRecover: Bool = false) {
        let phase: InkStatus.Phase
        switch worker.phase {
        case .running: phase = .running
        case .blocked: phase = .blocked
        case .paused: phase = .paused
        case .finished: phase = .finished
        case .partial: phase = worker.keptPartial == true ? .stopped : .partial
        case .stopped: phase = .stopped
        case .closed: phase = .closed
        }
        let result = worker.phase == .finished || worker.phase == .partial
        let verifiedEmpty =
            worker.repo != nil && !worker.coverage.isEmpty && worker.limitedCoverage == false
            && (worker.sourceWindow?.duration ?? 0) > 0
        let hasContent =
            !worker.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !worker.evidence.isEmpty || verifiedEmpty
        let failed = result && !hasContent
        let checks = result && worker.keptPartial != true ? DeviceCoverage(worker) : nil
        let fact: String
        if worker.phase == .partial && worker.keptPartial == true {
            fact = "Kept partial work"
        } else if let checks {
            fact =
                worker.responseStarted == nil
                ? "Partial answer · Check on the original iPhone" : checks.summary
        } else if result && hasContent {
            fact = Self.missingCoverageSummary(for: worker) ?? worker.sourceSummary ?? "Finding available"
        } else if worker.phase == .running {
            fact = worker.note
        } else {
            fact = Self.humanCause(for: worker)
        }
        let hasPendingChoice =
            (worker.phase == .blocked || worker.phase == .paused)
            && (worker.pendingTool != nil || worker.pageRequest != nil)
        self = Self.resolve(
            phase: phase, fact: fact, lastConfirmed: worker.updated, now: now, hasEvidence: hasContent,
            needsChoice: (!worker.isNetworkPaused && !worker.isPlanPaused
                && (hasPendingChoice || (worker.phase == .paused && canRecover && worker.canRetry)))
                || (failed && worker.retryable == true) || checks?.missing.isEmpty == false,
            failed: failed, isStopping: isStopping, onRequest: worker.stoppedOnRequest)
    }

    init(turn: Turn, now: Date = .now, stoppingWorkers: Set<UUID> = [], canRecover: Bool = false) {
        let statuses = turn.workers.map {
            Self(
                worker: $0, now: now, isStopping: stoppingWorkers.contains($0.generation),
                canRecover: canRecover)
        }
        let priorities: [InkStatus] = [.needsYou, .working, .paused, .ready, .stopped]
        self =
            statuses.first(where: \.isStopping)
            ?? priorities.lazy.compactMap { word in statuses.first { $0.word == word } }.first
            ?? Self.resolve(phase: .closed, fact: "No workers", lastConfirmed: nil, hasEvidence: false)
    }

    static func missingCoverageSummary(for worker: Worker) -> String? {
        var gaps = [String]()
        if worker.limitedCoverage ?? worker.coverage.contains("Partial coverage") {
            if worker.evidence.contains(where: { $0.pulls?.limited == true || $0.pulls?.unavailable == true })
            {
                gaps.append("not all related pull requests were available")
            } else {
                let scope = worker.repo.map { " in " + $0 } ?? ""
                gaps.append("changes outside the reviewed selection" + scope)
            }
        }
        for reading in worker.readings ?? [] where reading.instruction == worker.instructions.count - 1 {
            if let page = reading.page, let failure = page.failure {
                gaps.append(page.title + ": " + failure)
            }
        }
        if gaps.isEmpty, worker.phase == .partial, DeviceCoverage(worker) == nil {
            let detail = worker.note.trimmingCharacters(in: .whitespacesAndNewlines)
            gaps.append(detail.isEmpty ? "the full request" : detail)
        }
        return gaps.isEmpty ? nil : "Couldn't check · " + gaps.joined(separator: "; ")
    }

    static func missingCoverageSummary(for turn: Turn) -> String? {
        let hasFinding = turn.workers.contains { !$0.answer.isEmpty || !$0.evidence.isEmpty }
        let gaps = turn.workers.compactMap { worker -> String? in
            if let gap = missingCoverageSummary(for: worker) {
                return String(gap.dropFirst("Couldn't check · ".count))
            }
            guard hasFinding, !worker.stoppedOnRequest else { return nil }
            switch worker.phase {
            case .blocked, .paused, .stopped, .closed: break
            case .finished, .partial:
                guard Self(worker: worker).word == .stopped else { return nil }
            case .running: return nil
            }
            return worker.title + ": " + worker.note
        }
        return gaps.isEmpty ? nil : "Couldn't check · " + gaps.joined(separator: "; ")
    }

    static func humanCause(for worker: Worker) -> String {
        let note = worker.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if worker.phase == .stopped {
            if worker.voiceInterruptedContext == true { return "Stopped by your follow-up" }
            if worker.handoffTask != nil { return "Handed off to OpenAI" }
            if note.hasPrefix("Source removed.") { return "Source removed" }
            if note.hasPrefix("Web pages turned off") { return "Web pages turned off" }
            if worker.stoppedOnRequest {
                return worker.requestWithheld == true ? "Stopped before sending" : "You stopped this"
            }
            if note.hasPrefix("Replaced by your correction") { return "Stopped by your follow-up" }
            return shortNote(note, fallback: "Stopped")
        }
        if worker.isPlanPaused {
            if note.hasPrefix("Usage limit reached") { return "Usage limit reached" }
            if note.hasPrefix("OpenAI is limiting requests") { return "OpenAI is busy" }
            if note.hasPrefix("Plan availability couldn’t be checked") { return "Plan status unavailable" }
            return shortNote(note, fallback: "Usage limit reached")
        }
        if worker.isNetworkPaused {
            if let range = note.range(of: " at ") {
                let prefix = String(note[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prefix.isEmpty { return prefix }
            }
            return shortNote(note, fallback: "Connection lost")
        }
        if worker.phase == .paused {
            if note.hasPrefix("Paused when you signed out") { return "Paused when you signed out" }
            if note.hasPrefix("Paused when iOS ended background time") {
                return "Paused when iOS ended background time"
            }
            if note.hasPrefix("Paused in background") { return "Paused in background" }
            if worker.requestWithheld == true || note.hasPrefix("Paused before sending") {
                return "Paused before sending"
            }
            if note.hasPrefix("Interrupted on this iPhone")
                || note.hasPrefix("OpenAI started responding. No answer was saved")
                || note == worker.toolInterruption
            {
                return "Paused when Blot closed"
            }
            return shortNote(note, fallback: "Paused")
        }
        if worker.phase == .blocked {
            if worker.pendingTool != nil || worker.pageRequest != nil {
                return shortNote(note, fallback: "Needs your choice")
            }
            if let source = worker.lostAccess {
                if source == "ChatGPT" {
                    if note.contains("Test server access was revoked") {
                        return "Test server access was revoked"
                    }
                    if note.contains("plan usage is off") { return "ChatGPT plan usage is off" }
                    return "ChatGPT access revoked"
                }
                return note.isEmpty ? "Access to " + source + " expired" : shortNote(note, fallback: source)
            }
            if note.hasPrefix("Channel context changed") { return "Held for review" }
            if worker.requestWithheld == true {
                if note.hasPrefix("Connection interrupted before sending") { return "Offline before sending" }
                return "Held on this iPhone"
            }
            if note.hasPrefix("You’re offline") { return "You’re offline" }
            if note.hasPrefix("Connection lost")
                || note.hasPrefix("The stream ended before completion")
                || note.hasPrefix("Connection interrupted")
                || note.hasPrefix("OpenAI started responding. The connection ended")
            {
                return "Connection lost"
            }
            if note.hasPrefix("The request timed out") { return "Request timed out" }
            if note.hasPrefix("Couldn’t reach OpenAI") { return "Couldn’t reach OpenAI" }
            if note.hasPrefix("The answer stopped early") { return "Answer stopped early" }
            if note.hasPrefix("OpenAI encountered a server error") { return "OpenAI server error" }
            if note.hasPrefix("The answer reached its length limit") { return "Answer reached length limit" }
            if note.hasPrefix("This response reached its message limit") { return "Message limit reached" }
            if note.hasPrefix("OpenAI stopped this response because of a content filter") {
                return "Blocked by content filter"
            }
            if note.hasPrefix("The model ran out of time") { return "Model ran out of time" }
            if note.hasPrefix("OpenAI marked this response incomplete") { return "Response incomplete" }
            if note.hasPrefix("OpenAI couldn’t finish this request") { return "OpenAI couldn’t finish" }
            if note.hasPrefix("OpenAI couldn’t accept the request") { return "OpenAI rejected request" }
            if note.hasPrefix("This request includes an unsupported option") { return "Unsupported option" }
            if note.hasPrefix("ChatGPT didn’t authorize this operation") { return "Not authorized" }
            if note.hasPrefix("ChatGPT couldn’t verify access") { return "Couldn’t verify access" }
            if note.hasPrefix("This ChatGPT account or workspace isn’t eligible") {
                return "Workspace not eligible"
            }
            if note.hasPrefix("This account, workspace or region doesn’t allow") {
                return "Request not allowed"
            }
            if note.hasPrefix("This version of Blot used an unsupported OpenAI route")
                || note.hasPrefix("OpenAI didn’t accept this app registration")
            {
                return "Update Blot to continue"
            }
            if note.hasPrefix("OpenAI asked Blot to wait before renewing") {
                return "Session renewal delayed"
            }
            return shortNote(note, fallback: "Couldn't finish")
        }
        return shortNote(note, fallback: "Couldn't finish")
    }

    private static func shortNote(_ note: String, fallback: String) -> String {
        guard !note.isEmpty else { return fallback }
        let first = note.split(separator: ".", maxSplits: 1).first.map(String.init) ?? note
        let trimmed = first.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? fallback : trimmed
    }
}

struct EvidenceClaim: Identifiable, Equatable {
    let id: Int
    let part: WebAnswer.Part

    var text: String { part.label }
    var url: URL? { part.link }
    var sourceHost: String? { url?.host }
    var isStyledAsLink: Bool { url != nil }
    var attributed: AttributedString { part.attributed }

    static func inAnswer(_ text: String, worker: Worker, allowLinks: Bool = true) -> [Self] {
        guard !text.isEmpty else { return [] }
        if worker.phase != .running, let web = worker.webAnswer, text == web.plain {
            if allowLinks { return web.parts.enumerated().map { Self(id: $0.offset, part: $0.element) } }
            if web.parts.contains(where: { $0.pageTitle != nil }) {
                return [Self(id: 0, part: .init(text: web.parts.map(\.label).joined(), link: nil))]
            }
        }
        guard allowLinks, worker.phase != .running else {
            return [Self(id: 0, part: .init(text: text, link: nil))]
        }
        let reviewed = worker.citations(in: text).text
        return reviewed.runs.enumerated().map {
            Self(
                id: $0.offset,
                part: .init(text: String(reviewed.characters[$0.element.range]), link: $0.element.link))
        }
    }
}

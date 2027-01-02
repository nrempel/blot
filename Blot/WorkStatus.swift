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
            visibleFact = hasEvidence ? "" : "By you"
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
        } else {
            fact = worker.note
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

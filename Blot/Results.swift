import Foundation

/// Metadata for outputs retained when a new instruction replaces an answer.
struct RevisionStamp: Codable, Equatable {
    let offset: Int
    let generation: UUID
    let updated: Date?
    let phase: Worker.Phase
}

struct SavedAnswer: Identifiable {
    enum Key: Hashable {
        case generation(UUID)
        case legacy(UUID, Int)
    }
    let id: Key
    let date: Date?
    let phase: Worker.Phase?
    let text: String
    let instruction: String?

    var label: String {
        switch phase {
        case .finished: return "Finished"
        case .partial: return "Partial result"
        case nil: return "Status unknown"
        default: return "Incomplete"
        }
    }

    /// Only the visible output and explicitly selected citations. Never append the
    /// original instruction, account, file, channel brief or another worker's text.
    func export(including evidence: [Evidence] = [], coverage: String = "") -> String {
        var lines = [String]()
        if phase != .finished { lines.append(label + "\n") }
        lines.append(text)
        if !evidence.isEmpty {
            lines.append("\nSources")
            if !coverage.isEmpty { lines.append(coverage) }
            for item in evidence {
                lines.append(item.title)
                lines.append(item.url.absoluteString)
                if let pulls = item.pulls {
                    lines.append(pulls.summary)
                    for pull in pulls.items {
                        lines += [pull.label, pull.url.absoluteString]
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}

extension Worker {
    var savedAnswers: [SavedAnswer] {
        let positions = answerPositions ?? legacyPositions
        var answers = [(index: Int, order: Int, answer: SavedAnswer)]()
        func add(_ key: SavedAnswer.Key, _ index: Int, _ updated: Date?, _ phase: Phase?, _ text: String) {
            guard !text.isEmpty else { return }
            let answer = SavedAnswer(
                id: key, date: updated, phase: phase, text: text,
                instruction: instructions.indices.contains(index) ? instructions[index] : nil)
            answers.append((index, answers.count, answer))
        }
        for attempt in attempts ?? [] {
            add(.generation(attempt.id), attempt.instruction, attempt.updated, attempt.phase, attempt.answer)
        }
        for offset in previous.indices {
            let stamp = revisions?.first { $0.offset == offset }
            let key = stamp.map { SavedAnswer.Key.generation($0.generation) } ?? .legacy(id, offset)
            add(
                key, positions.indices.contains(offset) ? positions[offset] : -1, stamp?.updated,
                stamp?.phase, previous[offset])
        }
        if phase != .running {
            add(.generation(generation), instructions.count - 1, updated, phase, answer)
        }
        return answers.sorted { ($0.index, $0.order) > ($1.index, $1.order) }.map(\.answer)
    }
}

struct WorkMatch: Identifiable {
    let id: WorkerRoute
    let title: String
    let date: Date
    let status: String
    let answerID: SavedAnswer.Key?
    let preview: String
}

extension Channel {
    func work(matching query: String) -> [WorkMatch] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var rows = [WorkMatch]()
        for turn in turns {
            if Task.isCancelled { return [] }
            for worker in turn.workers {
                let matchesPrompt =
                    search.isEmpty || turn.prompt.localizedCaseInsensitiveContains(search)
                    || worker.title.localizedCaseInsensitiveContains(search)
                let selected = worker.savedAnswers.first { answer in
                    matchesPrompt || answer.text.localizedCaseInsensitiveContains(search)
                        || answer.instruction?.localizedCaseInsensitiveContains(search) == true
                }
                guard
                    matchesPrompt || selected != nil
                        || worker.instructions.contains(where: { $0.localizedCaseInsensitiveContains(search) }
                        )
                else { continue }
                let title = turn.workers.count == 1 ? turn.prompt : worker.title + " · " + turn.prompt
                rows.append(
                    WorkMatch(
                        id: WorkerRoute(channel: id, turn: turn.id, worker: worker.id),
                        title: String(title.prefix(160)),
                        date: selected?.date ?? (selected == nil ? worker.updated : nil) ?? turn.date,
                        status: selected.map {
                            ($0.id == .generation(worker.generation) ? "" : "Earlier · ") + $0.label
                        } ?? worker.phase.rawValue,
                        answerID: selected?.id, preview: String((selected?.text ?? worker.note).prefix(180))))
            }
        }
        return rows.sorted { $0.date > $1.date }
    }
}

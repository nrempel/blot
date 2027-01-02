import SwiftUI

extension ScheduleTime {
    /// The time of day in the job’s own zone, in the person’s format.
    var localClock: String {
        var calendar = Calendar(identifier: .gregorian)
        let zone = TimeZone(identifier: timezone) ?? .gmt
        calendar.timeZone = zone
        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: .now) else {
            return clock
        }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = zone
        return date.formatted(style)
    }

    /// The schedule in plain words. The zone is named only when it isn’t this iPhone’s.
    var summary: String {
        let zone = TimeZone(identifier: timezone) ?? .gmt
        guard zone.identifier != TimeZone.current.identifier else { return days + " at " + localClock }
        return days + " at " + localClock + " · "
            + (zone.localizedName(for: .generic, locale: .current) ?? timezone)
    }
}

/// Scheduled jobs for one channel, inline below its computer tasks.
struct ComputerJobs: View {
    @EnvironmentObject private var store: Store
    let channel: Channel

    var body: some View {
        if let computers = store.computers {
            ForEach(channel.computerSchedules ?? []) { job in
                JobCard(job: job, computers: computers)
            }
            StrayJobs(computers: computers)
        }
    }
}

/// Schedules Blot made on OpenAI that have no job on this iPhone.
private struct StrayJobs: View {
    @ObservedObject var computers: ComputerCenter
    @State private var confirming: String?
    @State private var busy = false

    var body: some View {
        if computers.connected && !computers.strays.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.exclamationmark").accessibilityHidden(true)
                    Text(ComputerTask.State.needsYou.rawValue).font(.headline)
                    if busy { ProgressView().controlSize(.small) }
                }
                Text(
                    "Your OpenAI account has ^[\(computers.strays.count) scheduled job](inflect: true) made by Blot that this iPhone doesn’t have, from another device or from before Blot was reinstalled. Any that isn’t paused keeps running and is billed to your OpenAI account."
                ).font(.footnote).accessibilityIdentifier("stray-fact")
                ForEach(computers.strays) { stray in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stray.paused ? "Paused" : "Still running").font(.footnote)
                        // The only thing that tells two of these apart, here and in the API account.
                        Text(stray.id).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            .accessibilityLabel("Schedule " + stray.id)
                        if confirming == stray.id {
                            Text("No more runs will start from it on any device. This can’t be undone.")
                                .font(.footnote)
                            HStack(spacing: 16) {
                                Button("Delete the schedule on OpenAI", role: .destructive) {
                                    confirming = nil
                                    busy = true
                                    Task {
                                        await computers.deleteStray(stray.id)
                                        busy = false
                                    }
                                }.accessibilityIdentifier("stray-delete-confirm")
                                Button("Cancel") { confirming = nil }
                            }
                        } else {
                            Button("Delete…", role: .destructive) { confirming = stray.id }
                                .accessibilityIdentifier("stray-delete")
                        }
                    }
                }
                .font(.subheadline).buttonStyle(.borderless).disabled(busy)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("stray-jobs")
        }
    }
}

private struct JobCard: View {
    let job: ComputerSchedule
    @ObservedObject var computers: ComputerCenter
    @State private var busy = false
    @State private var confirmingDelete = false

    private func run(_ work: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            await work()
            busy = false
        }
    }

    private var unreachable: Bool {
        job.unknown || job.hold == .key || job.hold == .missing || job.stranded != nil
    }

    private var next: String? {
        guard job.hold == nil, job.stranded == nil, !job.unknown, let next = job.time.next(after: .now) else {
            return nil
        }
        return scheduleNextLine(next, in: job.time.timezone)
    }

    private var spend: String {
        let limit = String(computers.runLimit / 100)
        var text =
            "About $" + limit + "/run · Best-effort cap"
        if job.spent > 0 {
            text += " About $" + String(format: "%.2f", Double(job.spent) / 100) + " reported so far."
        } else if job.receipts.contains(where: { $0.settled && $0.session != nil }) {
            text += " Cost not reported by OpenAI."
        }
        return text
    }

    var body: some View {
        let status = job.status
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.clock").accessibilityHidden(true)
                    Text(status.word.rawValue).font(.headline).accessibilityIdentifier("job-state")
                    if busy { ProgressView().controlSize(.small) }
                }
                Text(job.time.summary).font(.subheadline)
                Text(
                    job.testServer == true
                        ? "Test server on this Mac · not OpenAI" : "Each run is billed to your OpenAI account"
                ).font(.footnote).foregroundStyle(.secondary)
            }
            Text(job.prompt).font(.subheadline).lineLimit(4)
            Text(status.fact).font(.footnote).accessibilityIdentifier("job-fact")
            if let stale = job.stale { Text(stale).font(.footnote).foregroundStyle(.secondary) }
            if let next { Text(next).font(.footnote).foregroundStyle(.secondary) }
            Text(spend).font(.footnote).foregroundStyle(.secondary)
            DisclosureGroup("Details") {
                Text("Up to \(ComputerSchedule.dailyRuns) runs a day. Alerts may be late.")
                if !job.receipts.isEmpty {
                    DisclosureGroup("Log · " + String(job.receipts.count) + " run(s)") {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(job.receipts.reversed().prefix(30)) { ReceiptRow(receipt: $0) }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
                    }.accessibilityIdentifier("job-log")
                }
            }.font(.subheadline)
            if confirmingDelete {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        unreachable
                            ? "Blot can’t reach this schedule now. If you remove it from this iPhone only, it may keep running on OpenAI and costing money until you delete it in your OpenAI account."
                            : "No more runs will start. A run already in progress keeps its own card and Stop. Results already shown stay."
                    ).font(.footnote)
                    Button("Delete the schedule on OpenAI", role: .destructive) {
                        confirmingDelete = false
                        run { await computers.deleteJob(job.id) }
                    }.accessibilityIdentifier("job-delete")
                    if unreachable {
                        Button("Remove from this iPhone only", role: .destructive) {
                            confirmingDelete = false
                            run { await computers.deleteJob(job.id, force: true) }
                        }
                    }
                    Button("Cancel") { confirmingDelete = false }
                }.font(.subheadline).buttonStyle(.borderless).disabled(busy)
            }
            HStack(spacing: 16) {
                if !unreachable {
                    Button("Run now") { run { await computers.runNow(job.id) } }
                        .accessibilityIdentifier("job-run-now")
                }
                Menu("More") {
                    if !unreachable {
                        switch job.hold {
                        case .user, .openai:
                            Button("Resume", systemImage: "play") {
                                run { await computers.hold(job.id, paused: false) }
                            }
                        default:
                            Button("Pause", systemImage: "pause") {
                                run { await computers.hold(job.id, paused: true) }
                            }
                        }
                    }
                    Button("Check now", systemImage: "arrow.clockwise") {
                        run { await computers.checkJob(job.id) }
                    }
                    Button("Delete job…", systemImage: "trash", role: .destructive) {
                        confirmingDelete = true
                    }
                }.accessibilityIdentifier("job-more")
            }
            .font(.subheadline).buttonStyle(.borderless).disabled(busy)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("job-card")
    }
}

private struct ReceiptRow: View {
    let receipt: ComputerSchedule.Receipt

    private var stamp: Date.FormatStyle { .dateTime.weekday().month().day().hour().minute() }

    private var title: String {
        let when = (receipt.scheduled ?? receipt.started).formatted(stamp)
        return receipt.manual ? when + " · Run now" : when
    }

    /// Started, finished and cost, each only when known.
    private var detail: String {
        var text = "Started " + receipt.started.formatted(date: .omitted, time: .shortened)
        if let finished = receipt.finished {
            text += " · finished " + finished.formatted(date: .omitted, time: .shortened)
        } else if receipt.settled {
            text += " · end time not reported"
        }
        if let cost = receipt.costLine { text += " · " + cost }
        return text
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.footnote.weight(.semibold))
            Text(receipt.line).font(.footnote)
            if receipt.outcome != .missed {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            if !receipt.unchecked.isEmpty {
                Text("Couldn’t check: " + receipt.unchecked.joined(separator: "; ")).font(.caption)
            }
            ForEach(receipt.sources, id: \.self) { source in
                // Stored text is checked again before it becomes a link.
                if let url = URL(string: source), Untrusted.publicHost(url) != nil {
                    Link(source, destination: url).font(.caption).lineLimit(1)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Turns one finished result into a job. Nothing is sent until Start.
struct ScheduleSheetHost: View {
    @EnvironmentObject private var store: Store
    let draft: ScheduleDraft

    var body: some View {
        if let computers = store.computers { ScheduleSheet(computers: computers, draft: draft) }
    }
}

struct ScheduleSheet: View {
    private enum Repeat: String, CaseIterable, Identifiable {
        case daily = "Every day"
        case weekdays = "Weekdays"
        case weekly = "Weekly"
        var id: String { rawValue }
    }

    @ObservedObject var computers: ComputerCenter
    let draft: ScheduleDraft
    @Environment(\.dismiss) private var dismiss
    @State private var time =
        Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var pattern = Repeat.daily
    @State private var day = Calendar.current.component(.weekday, from: .now) - 1
    @State private var starting = false
    @State private var refusal: String?
    @State private var edited: String?

    private var text: String { edited ?? draft.prompt }
    private var request: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var chosen: ScheduleTime? {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: time)
        let days: [Int]
        switch pattern {
        case .daily: days = []
        case .weekdays: days = [1, 2, 3, 4, 5]
        case .weekly: days = [day]
        }
        return ScheduleTime(
            hour: parts.hour ?? 9, minute: parts.minute ?? 0, weekdays: days,
            timezone: TimeZone.current.identifier)
    }

    var body: some View {
        NavigationStack {
            Form {
                if computers.testServer {
                    Section { Label("Test server. Nothing here reaches OpenAI.", systemImage: "hammer") }
                }
                Section("Repeat this request") {
                    TextField(
                        "What should it do?", text: Binding(get: { text }, set: { edited = $0 }),
                        axis: .vertical
                    )
                    .lineLimit(1...4).disabled(starting).accessibilityIdentifier("schedule-prompt")
                    if let initial = draft.initialText, initial != draft.prompt, request == draft.prompt {
                        Button("Use composer draft") { edited = initial }
                            .disabled(starting)
                    }
                }
                if request == draft.prompt {
                    schedule
                } else {
                    Section {
                        Text("Changed requests need a successful run first.")
                        Button("Review in Use a computer") {
                            computers.scheduling = nil
                            computers.request(request, in: draft.channel)
                        }.disabled(request.isEmpty).accessibilityIdentifier("schedule-review")
                        Button("Use the last successful request") { edited = draft.prompt }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Do this every…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.disabled(starting)
                }
            }
            .interactiveDismissDisabled(starting)
        }
    }

    @ViewBuilder private var schedule: some View {
        Section {
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
            Picker("Repeat", selection: $pattern) {
                ForEach(Repeat.allCases) { Text($0.rawValue).tag($0) }
            }
            if pattern == .weekly {
                Picker("Day", selection: $day) {
                    ForEach(0..<7, id: \.self) { Text(ScheduleTime.days[$0]).tag($0) }
                }
            }
            if let chosen, let next = chosen.next(after: .now) {
                Text(scheduleNextLine(next, in: chosen.timezone))
            }
        }
        Section {
            Text(
                computers.testServer
                    ? "Test server · No OpenAI billing"
                    : "Your OpenAI API account pays, not your ChatGPT plan.")
            Text("About $" + String(computers.runLimit / 100) + "/run · Best-effort cap")
            Text("Read-only request. New sites need your approval.")
            if let store = computers.store {
                let channel = store.state.channels.first { $0.id == draft.channel }
                LabeledContent(
                    "Channel alerts",
                    value: store.channelAlerts(for: draft.channel).label(muted: channel?.muteResults == true))
            }
            DisclosureGroup("Details") {
                Text(
                    "OpenAI runs this even when Blot is closed, up to \(ComputerSchedule.dailyRuns) times a day."
                )
                Text(
                    "Every run leaves a receipt, but OpenAI may not report costs. Set a spending limit for your API project."
                )
                Text(
                    "Blot checks on launch and sometimes in the background. Alerts may be late; your preferences and quiet hours don’t change."
                )
            }
        }
        Section {
            if let refusal {
                Text(refusal).accessibilityIdentifier("schedule-refusal")
            }
            Button(starting ? "Starting…" : "Start") {
                guard let chosen else { return }
                starting = true
                Task {
                    refusal = await computers.start(draft, time: chosen)
                    starting = false
                    if refusal == nil { dismiss() }
                }
            }
            .disabled(starting || chosen == nil)
            .accessibilityIdentifier("schedule-start")
        }
    }
}

private func scheduleNextLine(_ date: Date, in timezone: String) -> String {
    var format = Date.FormatStyle().weekday().month().day().hour().minute()
    format.timeZone = TimeZone(identifier: timezone) ?? .gmt
    return "Next run about " + date.formatted(format) + " · " + timezone
}

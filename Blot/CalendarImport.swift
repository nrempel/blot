import EventKit
import EventKitUI
import SwiftUI

/// Include both zones when a meeting spans a daylight saving transition.
struct EventTiming: View {
    let start: Date
    let end: Date?

    private var label: String {
        let full = Date.FormatStyle.dateTime.weekday().month().day().hour().minute().timeZone()
        guard let end else { return start.formatted(full) }
        guard Calendar.current.isDate(start, inSameDayAs: end) else {
            return String(localized: "\(start.formatted(full)) – \(end.formatted(full))")
        }
        let clock = Date.FormatStyle.dateTime.hour().minute().timeZone()
        let zone = TimeZone.current
        if zone.secondsFromGMT(for: start) != zone.secondsFromGMT(for: end) {
            return String(localized: "\(start.formatted(full)) – \(end.formatted(clock))")
        }
        let first = start.formatted(.dateTime.weekday().month().day().hour().minute())
        return String(localized: "\(first) – \(end.formatted(clock))")
    }

    var body: some View {
        Text(verbatim: label)
    }
}

private struct CalendarChoice: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let account: String

    init(_ calendar: EKCalendar) {
        id = calendar.calendarIdentifier
        title = calendar.title
        account = calendar.source.title
    }
}

/// All EventKit objects and synchronous enumeration stay on this actor.
private actor CalendarReader {
    private let events = EKEventStore()

    func calendars() async throws -> [CalendarChoice] {
        if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
            _ = try await events.requestFullAccessToEvents()
        }
        try checkAccess()
        return events.calendars(for: .event).map(CalendarChoice.init).sorted { $0.title < $1.title }
    }

    private func checkAccess() throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
            throw Problem(
                String(
                    localized:
                        "To browse events, allow Full Access for Blot in Settings under Privacy & Security → Calendars."
                )
            )
        }
    }

    func read(_ choice: CalendarChoice) throws -> [CalendarMoment] {
        try checkAccess()
        guard let calendar = events.calendar(withIdentifier: choice.id), CalendarChoice(calendar) == choice
        else {
            throw Problem(String(localized: "The calendar changed. Choose it again."))
        }
        let now = Date()
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: now) else {
            throw Problem(String(localized: "Date unavailable."))
        }
        let predicate = events.predicateForEvents(withStart: now, end: end, calendars: [calendar])
        let rows = events.events(matching: predicate).compactMap { event -> CalendarMoment? in
            guard event.calendar?.calendarIdentifier == choice.id else { return nil }
            return CalendarMoment(
                title: event.title, start: event.startDate, now: now, end: end, allDay: event.isAllDay,
                cancelled: event.status == .canceled, finish: event.endDate)
        }
        try checkAccess()
        return rows.sorted { $0.start < $1.start }
    }
}

struct CalendarImport: View {
    let channelID: UUID
    @EnvironmentObject private var store: Store
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var reader = CalendarReader()
    @State private var calendars: [CalendarChoice]?
    @State private var choice: CalendarChoice?
    @State private var rows = [CalendarMoment]()
    @State private var selected = Set<UUID>()
    @State private var review: CalendarBatch?
    @State private var issue: String?
    @State private var loading = false
    @State private var revision = UUID()

    var body: some View {
        List {
            if loading {
                ProgressView("Opening Calendar…")
            } else if let review, let choice {
                Section {
                    Text("\(choice.account) · \(choice.title)").foregroundStyle(.secondary)
                    ForEach(review.events) { event in
                        eventDetails(event)
                    }
                } header: {
                    Text("Copy to \(store.channel.name)?")
                } footer: {
                    Text(
                        "Blot copies titles and times. End times help spot overlaps and are included only if you choose these events in Plan my day. Calendar changes won’t update these copies."
                    )
                }
                Button("Change selection") { self.review = nil }
            } else if let choice {
                Section("\(choice.account) · \(choice.title)") {
                    Button("Choose another calendar") {
                        self.choice = nil
                        selected = []
                        rows = []
                    }
                }
                Section("Timed events · Next 7 days") {
                    if rows.isEmpty { Text("No upcoming timed events to import.") }
                    let upcoming = store.channel.upcoming
                    ForEach(rows) { event in
                        eventRow(event, upcoming: upcoming)
                    }
                }
            } else if let calendars {
                Section("Choose one calendar") {
                    if calendars.isEmpty { Text("No calendars available.") }
                    ForEach(calendars) { calendar in
                        Button {
                            load(calendar)
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(calendar.title)
                                Text(calendar.account).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                Section {
                    Text("Choose upcoming events to prepare for in \(store.channel.name).")
                    Text(
                        "Apple requires Full Access to read events. This also grants write permission. Import only reads your selection."
                    )
                    Text(
                        "Choose one calendar to preview timed events over the next seven days. Nothing goes to OpenAI here."
                    )
                    Button("Choose calendar") { load(nil) }
                } footer: {
                    Text("You can revoke access in Settings. Delete saved copies separately in the brief.")
                }
            }
            if let issue { Text(issue).foregroundStyle(.secondary) }
            if let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Open Settings") { openURL(url) }
            }
        }
        .safeAreaBar(edge: .bottom) {
            if !loading, let choice, !selected.isEmpty {
                Button {
                    if let review {
                        save(review, choice: choice)
                    } else {
                        guard let batch = CalendarBatch(channel: channelID, rows: rows, selected: selected)
                        else {
                            reset()
                            issue = String(localized: "This selection changed. Choose your events again.")
                            return
                        }
                        review = batch
                    }
                } label: {
                    Text(
                        review == nil
                            ? String(localized: "Review selection · \(selected.count)")
                            : String(localized: "Save to brief · \(selected.count)")
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent).controlSize(.large).tint(.primary)
                .padding(.horizontal).padding(.vertical, 8)
            }
        }
        .navigationTitle("From Calendar").navigationBarTitleDisplayMode(.inline)
        .onChange(of: scene) { _, phase in if phase == .background { reset() } }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            if calendars != nil || choice != nil {
                reset()
                issue = String(localized: "Calendar changed. Choose your events again.")
            }
        }
        .onDisappear { reset() }
    }

    private func reset() {
        revision = UUID()
        calendars = nil
        choice = nil
        rows = []
        review = nil
        selected = []
        loading = false
        reader = CalendarReader()
    }

    private func load(_ selected: CalendarChoice?) {
        let key = revision
        issue = nil
        loading = true
        Task {
            defer { if key == revision { loading = false } }
            do {
                if let selected {
                    let result = try await reader.read(selected)
                    guard key == revision else { return }
                    rows = result
                    choice = selected
                } else {
                    let result = try await reader.calendars()
                    guard key == revision else { return }
                    calendars = result
                }
            } catch {
                guard key == revision else { return }
                reset()
                issue =
                    (error as? Problem)?.message
                    ?? String(localized: "Calendar couldn’t be opened. Check access in Settings.")
            }
        }
    }

    private func eventRow(_ event: CalendarMoment, upcoming: [BriefItem]) -> some View {
        let included = selected.contains(event.id)
        let saved = upcoming.contains {
            $0.text == event.title && $0.due == event.start
        }
        return Button {
            if !selected.insert(event.id).inserted { selected.remove(event.id) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(
                    systemName: saved
                        ? "bookmark.fill" : (included ? "checkmark.circle.fill" : "circle")
                )
                .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    eventDetails(event)
                    if saved { Text("In brief").font(.caption) }
                }
            }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .disabled(saved)
        .accessibilityAddTraits(included ? .isSelected : [])
    }

    private func eventDetails(_ event: CalendarMoment) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(event.title).multilineTextAlignment(.leading)
            EventTiming(start: event.start, end: event.finish)
                .font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }

    private func save(_ batch: CalendarBatch, choice: CalendarChoice) {
        guard !loading else { return }
        let key = revision
        loading = true
        issue = nil
        Task {
            do {
                let refreshed = try await reader.read(choice)
                guard revision == key, self.choice == choice else { return }
                guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else {
                    throw Problem(String(localized: "Check Calendar access and choose events again."))
                }
                try store.saveCalendarBatch(batch, current: refreshed)
                dismiss()
            } catch {
                guard revision == key else { return }
                reset()
                issue =
                    (error as? Problem)?.message ?? String(localized: "Check Calendar access and try again.")
            }
        }
    }
}

/// The system owns destination selection, editing and the Add button.
/// Never read back the event, request calendar access or save through the store.
struct CalendarEventEditor: UIViewControllerRepresentable {
    let draft: CalendarDraft
    let finish: @MainActor (Store.CalendarOutcome?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = draft.title
        event.startDate = draft.start
        event.endDate = draft.end
        event.timeZone = .current
        let editor = EKEventEditViewController()
        editor.eventStore = store
        editor.event = event
        editor.editViewDelegate = context.coordinator
        return editor
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    @MainActor final class Coordinator: NSObject, EKEventEditViewDelegate {
        private var finish: (@MainActor (Store.CalendarOutcome?) -> Void)?

        init(finish: @escaping @MainActor (Store.CalendarOutcome?) -> Void) {
            self.finish = finish
        }

        nonisolated func eventEditViewController(
            _ controller: EKEventEditViewController,
            didCompleteWith action: EKEventEditViewAction
        ) {
            // EventKitUI's delegate requirement is nonisolated. Only the
            // outcome crosses to the UI, never the editor or its event store.
            let outcome: Store.CalendarOutcome?
            switch action {
            case .saved: outcome = .added
            case .canceled: outcome = .canceled
            default: outcome = nil
            }
            Task { @MainActor in
                let callback = self.finish
                self.finish = nil
                callback?(outcome)
            }
        }
    }
}

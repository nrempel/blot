import EventKit
import SwiftUI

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
                "To browse events, allow Full Access for Blot in Settings under Privacy & Security → Calendars."
            )
        }
    }

    func read(_ choice: CalendarChoice) throws -> [CalendarMoment] {
        try checkAccess()
        guard let calendar = events.calendar(withIdentifier: choice.id), CalendarChoice(calendar) == choice
        else {
            throw Problem("The calendar changed. Choose it again.")
        }
        let now = Date()
        guard let end = Calendar.current.date(byAdding: .day, value: 7, to: now) else {
            throw Problem("Date unavailable.")
        }
        let predicate = events.predicateForEvents(withStart: now, end: end, calendars: [calendar])
        let rows = events.events(matching: predicate).compactMap { event -> CalendarMoment? in
            guard event.calendar?.calendarIdentifier == choice.id else { return nil }
            return CalendarMoment(
                title: event.title, start: event.startDate, now: now, end: end, allDay: event.isAllDay,
                cancelled: event.status == .canceled)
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
    @State private var review: CalendarMoment?
    @State private var issue: String?
    @State private var loading = false
    @State private var revision = UUID()

    var body: some View {
        List {
            if loading {
                ProgressView("Opening Calendar…")
            } else if let event = review, let choice {
                Section("Copy to " + store.channel.name + "?") {
                    Text(event.title)
                    Text(event.start, format: .dateTime.weekday().month().day().hour().minute())
                    Text(choice.account + " · " + choice.title).foregroundStyle(.secondary)
                }
                Section {
                    Button("Save follow-up") { save(event) }
                    Button("Choose another event") { review = nil }
                } footer: {
                    Text(
                        "Only the title and start time are copied. This stays on your iPhone unless you include it in a request. Changes in Calendar won’t update this copy."
                    )
                }
            } else if let choice {
                Section(choice.account + " · " + choice.title) {
                    Button("Choose another calendar") {
                        self.choice = nil
                        rows = []
                    }
                }
                Section("Timed events · Next 7 days") {
                    if rows.isEmpty { Text("No upcoming timed events to import.") }
                    ForEach(rows) { event in
                        Button {
                            review = event
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(event.title).multilineTextAlignment(.leading)
                                Text(event.start, format: .dateTime.weekday().month().day().hour().minute())
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }.padding(.vertical, 4)
                        }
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
                    Text("Bring an upcoming event into " + store.channel.name + " to prepare for it.")
                    Text(
                        "Apple requires Full Access to read events. This also grants write permission. Blot never changes Calendar."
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
        .navigationTitle("From Calendar").navigationBarTitleDisplayMode(.inline)
        .onChange(of: scene) { _, phase in if phase == .background { reset() } }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in
            if calendars != nil || choice != nil {
                reset()
                issue = "Calendar changed. Choose the event again."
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
                    (error as? Problem)?.message ?? "Calendar couldn’t be opened. Check access in Settings."
            }
        }
    }

    private func save(_ event: CalendarMoment) {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, event.start > Date(),
            rows.contains(event), store.channel.id == channelID
        else {
            reset()
            issue = "Check access and choose an upcoming event again."
            return
        }
        guard !store.channel.upcoming.contains(where: { $0.due == event.start && $0.text == event.title })
        else {
            issue = "This event is already in the brief."
            return
        }
        if store.reviseBrief(in: channelID, replacing: nil, with: event.entry()) {
            dismiss()
        } else {
            issue = "Couldn’t save the event. Check available storage."
        }
    }
}

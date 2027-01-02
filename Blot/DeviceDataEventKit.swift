import EventKit
import SwiftUI

/// Read-only EventKit adapter. It copies only the fields in `DeviceEvent`
/// and `DeviceReminder`, and never saves, removes or commits anything.
actor EventKitDeviceData: DeviceDataSource {
    private let store = EKEventStore()

    private func entity(_ kind: DeviceDataKind) -> EKEntityType { kind == .calendar ? .event : .reminder }

    private func check(_ kind: DeviceDataKind) throws {
        guard EKEventStore.authorizationStatus(for: entity(kind)) == .fullAccess else {
            throw DeviceDataProblem.unavailable(kind)
        }
    }

    func containers(_ kind: DeviceDataKind, asking: Bool) async throws -> [DeviceContainer] {
        if asking, EKEventStore.authorizationStatus(for: entity(kind)) == .notDetermined {
            _ =
                kind == .calendar
                ? try? await store.requestFullAccessToEvents()
                : try? await store.requestFullAccessToReminders()
        }
        try check(kind)
        return store.calendars(for: entity(kind)).map {
            DeviceContainer(id: $0.calendarIdentifier, title: $0.title, account: $0.source?.title ?? "")
        }
    }

    func events(from start: Date, to end: Date, in containers: [String]) async throws -> [DeviceEvent] {
        try check(.calendar)
        let calendars = store.calendars(for: .event).filter { containers.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { throw DeviceDataProblem.unavailable(.calendar) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).compactMap { event in
            // A canceled appointment is not on the person's schedule.
            guard event.status != .canceled, let id = event.calendar?.calendarIdentifier,
                containers.contains(id), let start = event.startDate, let end = event.endDate
            else { return nil }
            return DeviceEvent(
                title: event.title ?? "", start: start, end: end, allDay: event.isAllDay,
                location: event.location, container: id)
        }
    }

    func reminders(in containers: [String]) async throws -> [DeviceReminder] {
        try check(.reminders)
        let calendars = store.calendars(for: .reminder).filter { containers.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { throw DeviceDataProblem.unavailable(.reminders) }
        let predicate = store.predicateForReminders(in: calendars)
        return try await withCheckedThrowingContinuation { continuation in
            store.fetchReminders(matching: predicate) { found in
                guard let found else {
                    continuation.resume(throwing: DeviceDataProblem.unavailable(.reminders))
                    return
                }
                let zone = Calendar.current
                let rows = found.compactMap { item -> DeviceReminder? in
                    guard let id = item.calendar?.calendarIdentifier, containers.contains(id) else {
                        return nil
                    }
                    let parts = item.dueDateComponents
                    return DeviceReminder(
                        title: item.title ?? "", due: parts.flatMap { zone.date(from: $0) },
                        dueHasTime: parts?.hour != nil, completed: item.isCompleted, container: id)
                }
                continuation.resume(returning: rows)
            }
        }
    }
}

extension Store {
    static var systemDeviceData: any DeviceDataSource { EventKitDeviceData() }
}

/// Inline consent for one waiting Calendar or Reminders request.
struct DeviceDataConsentCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var store: Store
    let route: WorkerRoute
    let worker: Worker
    let query: DeviceDataQuery
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Blot wants to read " + query.kind.name, systemImage: query.kind.symbol)
                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
            Group {
                Text(query.kind.disclosure)
                Text("Asked for: " + query.request)
                Text("Choose what Blot can read across channels. Blot can’t add or change anything.")
            }.foregroundStyle(ReviewDetailStyle())
            Button("Choose " + query.kind.containers, systemImage: "checklist") { choosing = true }
                .buttonStyle(.bordered).controlSize(typeSize.isAccessibilitySize ? .regular : .large)
                .foregroundStyle(.primary)
                .accessibilityIdentifier("device-data-choose")
                .accessibilityHint("iOS may ask for access. Nothing is read until you allow it.")
        }
        .font(.footnote).padding(.top, 4)
        .accessibilityElement(children: .contain).accessibilityIdentifier("device-data-consent")
        .sheet(isPresented: $choosing) {
            DeviceDataChooser(kind: query.kind, action: "Allow") { chosen in
                store.allowDeviceData(route, worker: worker, containers: chosen, owner: store.state.owner)
            }
        }
    }
}

struct DeviceDataChooser: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    let kind: DeviceDataKind
    let action: String
    var marketplace = false
    let done: ([String]) -> Void
    @State private var rows: [DeviceContainer]?
    @State private var chosen = Set<String>()
    @State private var failure: String?
    @State private var requesting = false

    var body: some View {
        NavigationStack {
            List {
                if marketplace {
                    Section {
                        MarketplaceConsent(
                            summary: "Read only the " + kind.containers
                                + " you choose, to answer your questions.",
                            sent: kind.disclosure, recipient: "OpenAI under your ChatGPT plan.",
                            retention: "Disconnecting stops new reads. Existing answers stay in history.")
                    }
                }
                Section {
                    if let failure {
                        Text(failure)
                    } else if let rows {
                        if rows.isEmpty { Text("No " + kind.containers + " on this iPhone.") }
                        ForEach(rows) { row in
                            Toggle(
                                isOn: Binding(
                                    get: { chosen.contains(row.id) },
                                    set: { if $0 { chosen.insert(row.id) } else { chosen.remove(row.id) } })
                            ) {
                                VStack(alignment: .leading) {
                                    Text(verbatim: Untrusted.line(row.title))
                                    if !row.account.isEmpty {
                                        Text(verbatim: Untrusted.line(row.account)).font(.footnote)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                            // The app's ink tint makes an on switch solid white in dark mode.
                            .tint(scheme == .dark ? Color(.systemGray) : .primary)
                            .accessibilityIdentifier("device-data-" + row.id)
                        }
                    } else if marketplace && !requesting {
                        Button("Choose " + kind.containers) { requesting = true }
                            .frame(minHeight: 44).accessibilityIdentifier("marketplace-device-request")
                    } else {
                        ProgressView()
                    }
                } footer: {
                    if !marketplace { Text(kind.disclosure + " You can turn this off in Connections.") }
                }
            }
            .navigationTitle(kind.name).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action) {
                        done(Array(chosen).sorted())
                        dismiss()
                    }
                    .disabled(chosen.isEmpty)
                    .accessibilityIdentifier("device-data-allow")
                }
            }
        }
        .task(id: requesting) {
            guard !marketplace || requesting else { return }
            do {
                let found = try await store.deviceContainers(kind)
                let current = Set(store.state.deviceData?.allowed(kind) ?? [])
                chosen = current.intersection(found.map(\.id))
                rows = found
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

extension DeviceDataKind: Identifiable {
    var id: String { rawValue }
}

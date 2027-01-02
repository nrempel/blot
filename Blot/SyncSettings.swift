import Combine
import SwiftUI

/// Connects one open workspace to optional iCloud sync. Off until the person turns it on.
@MainActor final class SyncController: ObservableObject {
    @Published private(set) var status = SyncSession.Status.off
    @Published private(set) var pending = 0
    @Published private(set) var needsUpdate = false
    @Published private(set) var busy = false
    @Published var problem: String?
    /// The fictional tour uses storage in memory. Nothing leaves the simulator.
    private(set) var demo = false
    /// False when this build has no iCloud container or another workspace already syncs.
    private(set) var unavailable: String?
    private var session: SyncSession?
    private weak var store: Store?
    private var watcher: AnyCancellable?
    private var slot: AccountSlot?
    private let defaults = UserDefaults.standard
    private static let key = "syncWorkspace"

    var enabled: Bool { session?.enabled == true }

    var summary: String {
        switch status {
        case .off, .stopped: return "Off"
        case .syncing: return "Syncing"
        case .waiting: return "Waiting"
        case .ready: return needsUpdate ? "On · Update Blot" : "On"
        }
    }

    var detail: String? {
        switch status {
        case .off: return unavailable
        case .syncing: return "Syncing…"
        case .waiting(let message), .stopped(let message): return message
        case .ready(let date):
            if needsUpdate {
                return
                    "Some changes were made by a newer version of Blot. Update Blot on this iPhone to see them. They are safe in iCloud."
            }
            if pending > 0 { return "\(pending) changes waiting to upload." }
            guard let date else { return "On. Changes sync while Blot is open." }
            return "Up to date · " + date.formatted(date: .omitted, time: .shortened)
        }
    }

    /// Added to delete and clear confirmations so the effect on other devices is stated first.
    var erasureNote: String {
        enabled ? " iCloud sync is on, so this also removes it from iCloud and your other devices." : ""
    }

    func attach(_ store: Store) {
        guard self.store !== store else { return }
        watcher = nil
        self.store = store
        slot = store.account.slot
        session = nil
        unavailable = nil
        demo = store.tour
        let backend: (any SyncBackend)?
        let file: URL
        if demo {
            backend = InMemorySyncBackend()
            file = FileManager.default.temporaryDirectory.appending(
                path: "blot-demo-sync-" + UUID().uuidString)
        } else {
            backend = CloudSyncBackend()
            let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appending(path: "Local")
            file = store.account.slot.folder(in: root).appending(path: "sync.json")
        }
        guard let backend else {
            unavailable = "This build of Blot isn’t set up for iCloud. History stays on this iPhone."
            refresh()
            return
        }
        let made = SyncSession(file: file, backend: backend)
        made.changed = { [weak self] in self?.refresh() }
        session = made
        if !demo, !made.enabled, let other = defaults.string(forKey: Self.key),
            other != store.account.slot.key
        {
            unavailable =
                "iCloud sync is on for another ChatGPT account’s workspace on this iPhone. Turn it off there first."
        }
        refresh()
        watcher = store.$state.dropFirst().debounce(for: .seconds(3), scheduler: RunLoop.main)
            .sink { [weak self] state in
                guard let self, let session = self.session, session.enabled else { return }
                if session.hasLocalChanges(state) { Task { await self.sync() } } else { self.refresh() }
            }
        Task { await sync() }
    }

    private func refresh() {
        status = session?.status ?? .off
        pending = session?.pendingUploads ?? 0
        needsUpdate = session?.needsUpdate ?? false
    }

    private var ready: Bool {
        guard let store else { return false }
        if demo { return true }
        return store.canSwitch && store.historyAvailable && !store.identityMismatch && !store.wasInBackground
            && !store.sourceTour
    }

    func enable() async {
        guard let session, let store, unavailable == nil, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await session.enable()
            if !demo { defaults.set(store.account.slot.key, forKey: Self.key) }
            refresh()
            await sync()
        } catch {
            problem = SyncSession.message(error)
        }
    }

    func disable(eraseStored: Bool) async {
        guard let session, !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await session.disable(eraseStored: eraseStored)
            if !demo { defaults.removeObject(forKey: Self.key) }
        } catch {
            problem =
                "Couldn’t delete the iCloud copy. Sync is still on. Check your connection and try again."
        }
        refresh()
    }

    func sync() async {
        guard let session, session.enabled, let store else { return }
        await session.sync(
            read: { [weak self] in self?.ready == true ? store.state : nil },
            apply: { outcome in
                let previous = store.state
                store.state = outcome.state
                guard store.save() else {
                    store.state = previous
                    return false
                }
                if !outcome.removedReminders.isEmpty {
                    ReminderDelegate.clear(outcome.removedReminders, includingResults: true)
                }
                if !outcome.strandedJobs.isEmpty {
                    Task { await store.computers?.retire(outcome.strandedJobs) }
                }
                return true
            })
        if !session.enabled, !demo, defaults.string(forKey: Self.key) == slot?.key {
            defaults.removeObject(forKey: Self.key)
        }
        refresh()
    }
}

/// One row in channel details. The choice applies to the whole workspace.
struct SyncSettingsRow: View {
    @EnvironmentObject private var sync: SyncController

    var body: some View {
        Section {
            NavigationLink {
                SyncSettings()
            } label: {
                LabeledContent("iCloud sync", value: sync.summary)
            }
            .accessibilityIdentifier("sync-settings")
        } header: {
            Text("Your devices")
        } footer: {
            Text(
                sync.enabled
                    ? "Channels, messages, drafts and briefs sync privately. Sign-in stays on this iPhone."
                    : "Off. Everything stays on this iPhone.")
        }
    }
}

struct SyncSettings: View {
    @EnvironmentObject private var sync: SyncController
    @State private var review = false
    @State private var turnOff = false

    var body: some View {
        Form {
            Section {
                if sync.enabled {
                    LabeledContent("Status", value: sync.summary)
                    Button("Sync now") { Task { await sync.sync() } }
                        .disabled(sync.busy || sync.status == .syncing)
                    Button("Turn off iCloud sync", role: .destructive) { turnOff = true }
                        .disabled(sync.busy)
                } else {
                    Button("Turn on iCloud sync…") { review = true }
                        .disabled(sync.unavailable != nil || sync.busy)
                        .accessibilityIdentifier("sync-turn-on")
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if sync.demo { Text("Fictional demo. Nothing leaves this simulator.") }
                    if let detail = sync.detail { Text(detail) }
                    if !sync.enabled && sync.unavailable == nil {
                        Text("Off by default. Your history stays on this iPhone until you turn this on.")
                    }
                }
            }
            SyncDisclosureSections()
        }
        .navigationTitle("iCloud sync").navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $review) { SyncConsent().environmentObject(sync) }
        .confirmationDialog(
            "Turn off iCloud sync? Everything stays on this iPhone. Your other devices keep their copies.",
            isPresented: $turnOff, titleVisibility: .visible
        ) {
            Button("Turn off") { Task { await sync.disable(eraseStored: false) } }
            Button("Turn off and delete iCloud copy", role: .destructive) {
                Task { await sync.disable(eraseStored: true) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Deleting the iCloud copy turns sync off on your other devices too. Their history stays on each device."
            )
        }
        .alert(
            "iCloud sync",
            isPresented: Binding(get: { sync.problem != nil }, set: { if !$0 { sync.problem = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sync.problem ?? "")
        }
    }
}

private struct SyncDisclosureSections: View {
    var body: some View {
        Section("What syncs") {
            ForEach(SyncDisclosure.synced, id: \.self) { Label($0, systemImage: "icloud") }
        }
        Section("Stays on this iPhone") {
            ForEach(SyncDisclosure.local, id: \.self) { Label($0, systemImage: "iphone") }
        }
        Section {
            ForEach(SyncDisclosure.rules, id: \.self) { Text($0) }
        } header: {
            Text("How it behaves")
        } footer: {
            Text(SyncDisclosure.protection)
        }
    }
}

/// Shown before sync turns on. Dismissing it changes nothing.
private struct SyncConsent: View {
    @EnvironmentObject private var sync: SyncController
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(
                        "Blot will copy this workspace to your private iCloud database and merge it with your other devices that have sync on."
                    )
                }
                SyncDisclosureSections()
                Section {
                    Button("Turn on") {
                        Task {
                            await sync.enable()
                            dismiss()
                        }
                    }
                    .disabled(sync.busy).accessibilityIdentifier("sync-confirm")
                    Button("Not now", role: .cancel) { dismiss() }
                }
            }
            .navigationTitle("Before you turn on sync").navigationBarTitleDisplayMode(.inline)
        }
    }
}

import SwiftUI
import UserNotifications

struct ChannelPage: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var sync: SyncController
    @EnvironmentObject private var store: Store
    let reminderItem: UUID?
    let close: () -> Void
    let open: (UUID) -> Void
    let reuse: (Revisit) -> Void
    let editFollowUp: (BriefItem) -> Void
    let reviewSource: () -> Void

    @State private var returningToConversation = false
    @State private var composerNotice: String?
    @State private var purpose: String?
    @State private var fact = ""
    @State private var addingPreference = false
    @State private var page: Page?
    @State private var pickingIcon = false
    @State private var confirmation: ChannelAction?
    @State private var rename = false
    @State private var newName = ""
    @State private var issue: String?
    @State private var settingAlerts = false
    @State private var changingReminder = false
    @State private var loadedReminders = false
    @State private var reminders: [ChannelReminder] = []
    @State private var savedReminders: [UUID: SavedReminder] = [:]

    private enum ChannelAction: String {
        case archive = "Archive channel"
        case clear = "Clear channel"
        case delete = "Delete channel"
    }

    private enum Page: Hashable { case alerts, context, reminders, shortcuts, allUpcoming }

    private enum Upcoming: Identifiable {
        case followUp(BriefItem, ChannelReminder?)
        case reminder(ChannelReminder)
        case docs(DocsWatch)
        case check(String, ReturnCheck, Date)

        var id: UUID {
            switch self {
            case .followUp(let item, _): item.id
            case .reminder(let row): row.id
            case .docs(let watch): watch.id
            case .check(_, let check, _): check.id
            }
        }

        var date: Date {
            switch self {
            case .followUp(let item, let alert): alert?.schedule.date ?? item.due ?? .distantFuture
            case .reminder(let row): row.schedule.date
            case .docs(let watch): watch.next
            case .check(_, _, let date): date
            }
        }
    }

    private var channel: Channel { store.channel }
    private var home: Bool { channel.id == store.state.channels.first?.id }
    private var editable: Bool { !store.locked && !store.identityMismatch && channel.archived != true }
    private var canFill: Bool {
        store.canChangeDraft && channel.draft.isEmpty && channel.carriesOnlyText
    }

    var body: some View {
        let entries = ChannelPageEntries(channel)
        let rows = upcoming(entries.followUps)
        ScrollViewReader { reader in
            List {
                #if DEBUG
                    if store.testServerMode {
                        Section {
                            TestServerBadge()
                            Text(store.label == nil ? "Signed out" : "No ChatGPT account is used.")
                                .foregroundStyle(.secondary)
                        }
                    }
                #endif
                header(entries.roles.first)
                problem
                if channel.turns.isEmpty, rows.isEmpty, (channel.routines ?? []).isEmpty,
                    entries.notes.isEmpty, channel.preference.isEmpty
                {
                    starters
                }
                shortcuts
                comingUp(rows, completed: entries.completed)
                #if DEBUG
                    if store.personalTour { RoutineReceiptsSection(channel: channel.id) }
                #endif
                ChannelResultRows(latestOnly: true, reuse: reuse, open: open, close: close)
                remembers(entries.notes)
            }
            .onChange(of: reminderItem, initial: true) { _, id in
                if let id { reader.scrollTo(id, anchor: .center) }
            }
        }
        .navigationTitle(channel.name).navigationBarTitleDisplayMode(.inline)
        .onAppear {
            // Popping both pages at once can reveal the sidebar in a compact split view.
            if returningToConversation { dismiss() }
        }
        .onDisappear {
            // Presenting the draft notice during the pop can strand the user on this page.
            if let composerNotice, store.issue == nil { store.issue = composerNotice }
        }
        .task(id: page) { await refreshReminders() }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                alertsMenu
                moreMenu
            }
        }
        .navigationDestination(item: $page) { destination in
            switch destination {
            case .alerts: ProactiveUpdatesSettings(channelID: channel.id)
            case .context: context
            case .reminders: reminderManager
            case .shortcuts: routineManager
            case .allUpcoming:
                List {
                    problem
                    ForEach(upcoming(ChannelPageEntries(channel).followUps)) { upcomingRow($0) }
                    NavigationLink("Manage reminders") { reminderManager }
                }.navigationTitle("Reminders").navigationBarTitleDisplayMode(.inline)
            }
        }
        .deferReminderNavigation(
            while: purpose != nil || !fact.isEmpty || pickingIcon || rename || confirmation != nil
                || settingAlerts || changingReminder
        )
        .alert("Rename channel", isPresented: $rename) {
            TextField("Name", text: $newName)
            Button("Save") {
                store.channel.name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                store.save()
            }.disabled(!store.state.availableName(newName, excluding: channel.id))
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            confirmation?.rawValue ?? "",
            isPresented: Binding(get: { confirmation != nil }, set: { if !$0 { confirmation = nil } }),
            titleVisibility: .visible, presenting: confirmation
        ) { action in
            Button(action.rawValue, role: .destructive) { perform(action) }
        } message: { action in
            Text(confirmationMessage(action))
        }
    }

    @ViewBuilder private var problem: some View {
        if let issue {
            Text(issue).font(.subheadline).foregroundStyle(.secondary)
                .accessibilityIdentifier("channel-page-issue")
        }
    }

    private func header(_ item: BriefItem?) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if home {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                        .font(.title2).foregroundStyle(.secondary).accessibilityHidden(true)
                } else {
                    channelIcon
                }
                Text(channel.name).font(.largeTitle.weight(.semibold)).accessibilityAddTraits(.isHeader)
                if purpose != nil {
                    TextField(
                        "What should Blot look after?",
                        text: Binding(get: { purpose ?? "" }, set: { purpose = $0 }), axis: .vertical
                    ).lineLimit(1...4).accessibilityIdentifier("channel-purpose")
                    controls {
                        Button {
                            var updated = item ?? BriefItem(kind: .remit, text: "", shared: true)
                            updated.text = trimmed(purpose ?? "")
                            if saveEntry(updated, replacing: item) { purpose = nil }
                        } label: {
                            actionTitle("Save")
                        }.disabled(!valid(purpose ?? ""))
                        Button(role: .cancel) {
                            purpose = nil
                        } label: {
                            actionTitle("Cancel")
                        }
                    }.buttonStyle(.borderless)
                } else {
                    Button {
                        purpose = item?.text ?? ""
                    } label: {
                        Label(item?.text ?? "Add a purpose…", systemImage: "pencil")
                            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                            .multilineTextAlignment(.leading)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(.secondary).disabled(!editable)
                    .accessibilityIdentifier("describe-channel").accessibilityHint("Edit channel purpose")
                }
            }.padding(.vertical, 8).listRowBackground(Color.clear)
        }
    }

    private var channelIcon: some View {
        let symbol =
            ChannelPresets.validatedIcon(channel.icon) ?? ChannelPresets.derive(from: channel.name).icon
        return VStack(alignment: .leading, spacing: 8) {
            Button {
                pickingIcon.toggle()
            } label: {
                HStack(spacing: 6) {
                    ChannelSymbol(symbol: symbol, size: 44)
                    Image(systemName: pickingIcon ? "chevron.up" : "chevron.down")
                        .font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Change icon")
            .accessibilityValue(ChannelIconPicker.name(for: symbol))
            .accessibilityIdentifier("edit-channel-icon")
            if pickingIcon {
                ChannelIconPicker(selected: symbol) { icon in
                    if store.setChannelIcon(icon, in: channel.id) {
                        pickingIcon = false
                        issue = nil
                    } else {
                        issue = "Couldn’t change the icon. Try again."
                    }
                }
            }
        }
    }

    private var starters: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("What would you like to do in this channel?").font(.headline)
                ForEach(
                    ["Help me plan my week", "Summarize a link or note", "Set a reminder for tomorrow"],
                    id: \.self
                ) { prompt in
                    draftChip(prompt, symbol: "arrow.turn.down.right", prompt: prompt)
                }
            }.padding(.vertical, 6)
        }
    }

    @ViewBuilder private var shortcuts: some View {
        if let routines = channel.routines, !routines.isEmpty {
            Section("Shortcuts") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(routines) { routine in
                        draftChip(routine.name, symbol: "text.badge.plus", prompt: routine.instructions)
                    }
                }.padding(.vertical, 4)
                NavigationLink("Manage shortcuts") { routineManager }.accessibilityIdentifier("routines")
            }
        }
    }

    private func draftChip(_ title: String, symbol: String, prompt: String) -> some View {
        Button {
            guard canFill else { return }
            store.draft = prompt
            close()
        } label: {
            Label(title, systemImage: symbol).multilineTextAlignment(.leading)
                .frame(minHeight: 44).padding(.horizontal, 12)
                .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless).disabled(!canFill)
        .accessibilityHint("Fills the composer without sending")
    }

    private var routineManager: some View {
        ChannelRoutines {
            composerNotice = store.issue
            store.issue = nil
            returningToConversation = true
        }
    }

    private var reminderManager: some View {
        ChannelReminders { returningToConversation = true }
    }

    private func upcoming(_ followUps: [BriefItem]) -> [Upcoming] {
        let targets = Set(followUps.map(\.reminderID))
        var rows = followUps.map { item in
            Upcoming.followUp(item, reminders.first { $0.id == item.reminderID })
        }
        rows += reminders.filter { row in
            !targets.contains(row.id) && channel.turns.contains { $0.id == row.id }
        }
        .map(Upcoming.reminder)
        if let watch = channel.docsWatch, watch.pending == nil { rows.append(.docs(watch)) }
        if let repo = channel.repo, let check = channel.onReturn, let date = check.next {
            rows.append(.check(repo, check, date))
        }
        return rows.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }
    }

    @ViewBuilder private func comingUp(_ rows: [Upcoming], completed: [BriefItem]) -> some View {
        let linked = rows.first { $0.id == reminderItem }
        let visible = linked.map { selected in [selected] + rows.filter { $0.id != selected.id } } ?? rows
        if !visible.isEmpty {
            Section("Coming up") {
                ForEach(visible.prefix(3)) { upcomingRow($0).id($0.id) }
                if rows.count > 3 {
                    Button("All reminders") {
                        page =
                            rows.allSatisfy { if case .reminder = $0 { true } else { false } }
                            ? .reminders : .allUpcoming
                    }
                }
            }
        }
        if let item = completed.first(where: { $0.id == reminderItem }) {
            Section("Completed") {
                ChannelFollowUpRow(item: item, open: open, close: close, edit: editFollowUp)
            }
        }
    }

    @ViewBuilder private func upcomingRow(_ row: Upcoming) -> some View {
        switch row {
        case .followUp(let item, let alert):
            if row.id == reminderItem {
                ChannelFollowUpRow(item: item, open: open, close: close, edit: editFollowUp)
            } else {
                reminderRow(
                    item.text, date: row.date, zone: alert?.schedule.zone ?? .current,
                    canComplete: loadedReminders && (alert?.schedule.frequency ?? .once) == .once,
                    canSnooze: canSnooze(item, alert: alert)
                ) {
                    Button {
                        editFollowUp(item)
                    } label: {
                        actionTitle("Edit")
                    }
                    .accessibilityLabel("Edit " + item.text)
                    if let alert, alert.schedule.frequency != .once {
                        NavigationLink {
                            reminderManager
                        } label: {
                            actionTitle("Reminders")
                        }
                    }
                } complete: {
                    changeFollowUp(item, alert: alert, complete: true)
                } snooze: {
                    changeFollowUp(item, alert: alert, complete: false)
                }
            }
        case .reminder(let alert):
            let title = savedReminders[alert.id]?.what ?? alert.prompt
            if alert.schedule.frequency == .once {
                reminderRow(title, date: row.date, zone: alert.schedule.zone) {
                    EmptyView()
                } complete: {
                    changeReminder(alert, complete: true)
                } snooze: {
                    changeReminder(alert, complete: false)
                }
            } else {
                NavigationLink {
                    reminderManager
                } label: {
                    timing(title, date: row.date, zone: alert.schedule.zone)
                }
                .accessibilityHint("Opens Reminders to edit the repeating schedule")
            }
        case .docs(let watch):
            NavigationLink {
                DocsWatchDetails(id: watch.id, close: close)
            } label: {
                timing("OpenAI Docs check", date: row.date)
            }
        case .check(let repo, _, _):
            NavigationLink {
                ReturnCheckSettings(channel: channel.id, repo: repo)
            } label: {
                timing("Check when I return", date: row.date)
            }
        }
    }

    private func timing(_ title: String, date: Date, zone: TimeZone = .current) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(date, format: .dateTime.weekday().month().day().hour().minute())
                .environment(\.timeZone, zone).font(.subheadline).foregroundStyle(.secondary)
        }.frame(minHeight: 44, alignment: .leading)
    }

    private func reminderRow<Details: View>(
        _ title: String, date: Date, zone: TimeZone, canComplete: Bool = true, canSnooze: Bool = true,
        @ViewBuilder details: () -> Details,
        complete: @escaping () -> Void, snooze: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            timing(title, date: date, zone: zone).accessibilityElement(children: .combine)
            controls {
                if canComplete {
                    Button(action: complete) { actionTitle("Complete") }
                        .accessibilityLabel("Complete " + title)
                }
                if canSnooze {
                    Button(action: snooze) { actionTitle("Snooze") }
                        .accessibilityLabel("Snooze " + title).accessibilityHint("Moves it one hour later")
                }
                details()
            }.buttonStyle(.borderless).disabled(!editable || changingReminder)
        }.padding(.vertical, 4)
    }

    private func actionTitle(_ title: String) -> some View {
        Text(title).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
            .frame(minWidth: 44, minHeight: 44).padding(.horizontal, 8)
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
    }

    private func controls<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        ViewThatFits(in: .horizontal) {
            if !typeSize.isAccessibilitySize {
                HStack(spacing: 8, content: content).fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 8, content: content)
        }
    }

    private func refreshReminders() async {
        guard !store.tour, !store.sourceTour else {
            loadedReminders = true
            return
        }
        let key = SavedReminder.key(for: store)
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard !Task.isCancelled, key == SavedReminder.key(for: store) else { return }
        let saved = SavedReminder.load(key)
        let pending = requests.compactMap { request -> PendingReminder? in
            guard let id = ReminderDelegate.reminderID(request.identifier), saved[id] == nil,
                let schedule = ReminderDelegate.originalSchedule(of: request),
                let date = (request.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()
            else { return nil }
            return PendingReminder(
                id: id,
                schedule: ReminderSchedule(date: date, frequency: schedule.frequency, zone: schedule.zone))
        }
        savedReminders = saved
        reminders = channel.reminders(
            pending
                + saved.map { id, value in
                    let schedule = value.schedule
                    return PendingReminder(
                        id: id,
                        schedule: ReminderSchedule(
                            date: schedule.nextDate, frequency: schedule.frequency, zone: schedule.zone))
                }, now: .now)
        loadedReminders = true
    }

    private func canSnooze(_ item: BriefItem, alert: ChannelReminder?) -> Bool {
        loadedReminders && item.calendarCopy != true && (alert?.schedule.frequency ?? .once) == .once
    }

    private func changeFollowUp(_ item: BriefItem, alert: ChannelReminder?, complete: Bool) {
        guard loadedReminders, !changingReminder, (alert?.schedule.frequency ?? .once) == .once,
            complete || canSnooze(item, alert: alert)
        else { return }
        let key = SavedReminder.key(for: store)
        let saved = SavedReminder.load(key)[item.reminderID]
        var updated = item
        updated.done = complete
        let next = complete ? nil : snoozed(alert?.schedule.date ?? item.due ?? .now)
        if let next { updated.due = max(item.due ?? next, next) }
        guard saveEntry(updated, replacing: item) else { return }
        if let alert, let next, let moved = channel.upcoming.first(where: { $0.id == item.id }) {
            let replacedAlert = moved.reminderID != item.reminderID
            if replacedAlert { SavedReminder.set(nil, id: item.reminderID, key: key) }
            let schedule = ReminderSchedule(date: next, frequency: .once, zone: alert.schedule.zone)
            let reminder = ChannelReminder(
                id: moved.reminderID, prompt: moved.text, due: moved.due, schedule: schedule)
            snoozeReminder(reminder, schedule: schedule, saved: saved, keepOnFailure: replacedAlert)
            return
        }
        SavedReminder.set(nil, id: item.reminderID, key: key)
        changingReminder = true
        Task {
            defer { changingReminder = false }
            await refreshReminders()
        }
    }

    private func snoozed(_ date: Date) -> Date {
        max(date, .now).addingTimeInterval(3600)
    }

    private func changeReminder(_ row: ChannelReminder, complete: Bool) {
        guard row.schedule.frequency == .once, editable, !changingReminder,
            channel.reminderTarget(row.id, prompt: row.prompt, due: row.due)
        else { return }
        let key = SavedReminder.key(for: store)
        let saved = SavedReminder.load(key)[row.id]
        if complete {
            SavedReminder.set(nil, id: row.id, key: key)
            ReminderDelegate.clear([row.id])
            reminders.removeAll { $0.id == row.id }
            issue = nil
            return
        }
        let schedule = ReminderSchedule(
            date: snoozed(row.schedule.date), frequency: .once, zone: row.schedule.zone)
        snoozeReminder(row, schedule: schedule, saved: saved)
    }

    private func snoozeReminder(
        _ row: ChannelReminder, schedule: ReminderSchedule, saved: SavedReminder?, keepOnFailure: Bool = false
    ) {
        let key = SavedReminder.key(for: store)
        let updated = SavedReminder(
            what: saved?.what ?? row.prompt, schedule: schedule, version: saved?.version,
            proposalID: saved?.proposalID)
        changingReminder = true
        Task {
            defer { changingReminder = false }
            do {
                let authorized = try await ReminderDelegate.requestDueAccess()
                guard key == SavedReminder.key(for: store), editable,
                    channel.reminderTarget(row.id, prompt: row.prompt, due: row.due)
                else { return }
                if authorized {
                    let trigger = UNCalendarNotificationTrigger(
                        dateMatching: schedule.components, repeats: false)
                    try await ReminderDelegate.addReminder(row.id, trigger: trigger, version: updated.version)
                }
                guard key == SavedReminder.key(for: store),
                    channel.reminderTarget(row.id, prompt: row.prompt, due: row.due)
                else { return }
                if !authorized { ReminderDelegate.clear([row.id]) }
                SavedReminder.set(updated, id: row.id, key: key)
                issue = authorized ? nil : "Snoozed in Blot. Notifications are off."
                await refreshReminders()
            } catch {
                guard key == SavedReminder.key(for: store),
                    channel.reminderTarget(row.id, prompt: row.prompt, due: row.due)
                else { return }
                if keepOnFailure {
                    SavedReminder.set(updated, id: row.id, key: key)
                    issue = "Snoozed in Blot, but this iPhone couldn’t move the alert."
                } else {
                    issue = "Couldn’t snooze this reminder. Try again."
                }
                await refreshReminders()
            }
        }
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func valid(_ value: String) -> Bool {
        let value = trimmed(value)
        return !value.isEmpty && value.count <= 600
    }

    private func saveEntry(_ value: BriefItem?, replacing item: BriefItem?) -> Bool {
        guard editable, store.reviseBrief(in: channel.id, replacing: item, with: value) else {
            issue = "Couldn’t save this change. Check the entry and try again."
            return false
        }
        issue = nil
        return true
    }

    private func addFact() {
        guard valid(fact), saveEntry(BriefItem(kind: .fact, text: trimmed(fact)), replacing: nil) else {
            return
        }
        fact = ""
    }

    private func remembers(_ notes: [BriefItem]) -> some View {
        Section("What Blot remembers") {
            ForEach(notes) { item in
                ChannelNoteRow(channel: channel.id, item: item, open: open)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        if editable {
                            Button("Forget", systemImage: "trash", role: .destructive) {
                                _ = saveEntry(nil, replacing: item)
                            }
                        }
                    }
            }
            if !channel.preference.isEmpty || addingPreference {
                WritingPreferenceRow(open: open, adding: $addingPreference)
            }
            if editable {
                TextField("Add a fact…", text: $fact)
                    .frame(minHeight: 44).submitLabel(.done).onSubmit(addFact)
                    .accessibilityIdentifier("channel-add-fact")
                if !fact.isEmpty {
                    Button("Add", action: addFact).disabled(!valid(fact))
                }
            }
        }
    }

    private var alertsMenu: some View {
        let current = store.channelAlerts(for: channel.id)
        let muted = channel.muteResults == true
        return Menu {
            ForEach(ChannelAlerts.allCases, id: \.self) { choice in
                alertChoice(choice.label, choice, selected: current == choice && !muted)
            }
            alertChoice("Muted", .inBlotOnly, selected: muted && !current.isEnabled, mute: true)
            Button("Quiet hours", systemImage: "moon") { page = .alerts }
                .accessibilityIdentifier("proactive-updates-link")
        } label: {
            Label("Alerts", systemImage: muted ? "bell.slash" : "bell")
        }
        .accessibilityIdentifier("channel-alerts-menu")
        .accessibilityValue(current.label(muted: muted))
    }

    private func alertChoice(
        _ title: String, _ choice: ChannelAlerts, selected: Bool, mute: Bool = false
    ) -> some View {
        Button {
            guard !selected else { return }
            let id = channel.id
            settingAlerts = true
            Task {
                defer { settingAlerts = false }
                do {
                    try await store.setChannelAlerts(choice, in: id, muted: mute) {
                        try await ReminderDelegate.requestDueAccess()
                    }
                    issue = nil
                } catch {
                    issue = error.localizedDescription
                }
            }
        } label: {
            if selected { Label(title, systemImage: "checkmark") } else { Text(title) }
        }.disabled(!editable || settingAlerts)
            .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var moreMenu: some View {
        Menu("Channel actions", systemImage: "ellipsis.circle") {
            if !home {
                Button("Rename channel", systemImage: "pencil") {
                    newName = channel.name
                    rename = true
                }
                if channel.archived == true {
                    Button("Restore to recent", systemImage: "archivebox") {
                        store.channel.archived = false
                        store.save()
                    }
                } else {
                    Button(channel.pinned ? "Unpin channel" : "Pin channel", systemImage: "pin") {
                        store.channel.pinned.toggle()
                        store.save()
                    }
                    Button("Archive channel", systemImage: "archivebox") { confirmation = .archive }
                }
            }
            if !channel.turns.isEmpty && !store.tour && !store.sourceTour {
                ShareLink(
                    "Share transcript",
                    item: channel.turns.map { turn in
                        turn.prompt + "\n" + turn.workers.map(\.answer).joined(separator: "\n")
                    }.joined(separator: "\n\n"))
            }
            Menu("More", systemImage: "ellipsis") {
                Button("Context & memory", systemImage: "text.book.closed") { page = .context }
                Button("Reminders", systemImage: "bell") { page = .reminders }
                Button("Manage shortcuts", systemImage: "bookmark") { page = .shortcuts }
                    .accessibilityIdentifier("manage-shortcuts")
                Button("Clear channel", systemImage: "eraser", role: .destructive) { confirmation = .clear }
                if !home {
                    Button("Delete channel", systemImage: "trash", role: .destructive) {
                        confirmation = .delete
                    }
                }
            }
        }.accessibilityIdentifier("channel-more-menu")
    }

    private var context: some View {
        let entries = ChannelPageEntries(channel)
        return List {
            memory
            if !entries.roles.isEmpty {
                Section("Purpose") {
                    ForEach(entries.roles) { item in
                        ChannelNoteRow(channel: channel.id, item: item, open: open)
                    }
                }
            }
            LivingDocumentRows()
            HandoffEntry(done: close)
            Section {
                if entries.followUps.count > 1 {
                    NavigationLink("Plan together") {
                        PlanFollowUps(channelID: channel.id, closeBrief: close)
                    }
                }
                ForEach(entries.followUps + entries.completed) { item in
                    ChannelFollowUpRow(item: item, open: open, close: close, edit: editFollowUp)
                }
                if let watch = channel.docsWatch {
                    NavigationLink("OpenAI Docs check") { DocsWatchDetails(id: watch.id, close: close) }
                }
                if let repo = channel.repo {
                    NavigationLink("Check when I return") {
                        ReturnCheckSettings(channel: channel.id, repo: repo)
                    }
                }
            }
            Section {
                if channel.webPages == true {
                    Button("Turn off public web pages") { store.allowWebPages(false) }
                        .accessibilityIdentifier("web-pages-toggle")
                }
                if addingPreference {
                    WritingPreferenceRow(open: open, adding: $addingPreference)
                } else if channel.preference.isEmpty {
                    Button("Add writing preference") { addingPreference = true }
                }
                if !channel.files.isEmpty {
                    NavigationLink("Find files") { WorkHistory(reuse: reuse, open: open, close: close) }
                }
                if !store.tour && !store.sourceTour {
                    NavigationLink("From Calendar") { CalendarImport(channelID: channel.id) }
                    NavigationLink("Reuse a brief") {
                        ReuseBrief(channelID: channel.id, owner: store.state.owner, close: close)
                            .deferReminderNavigation(while: true)
                    }
                }
            }
        }.navigationTitle("Context & memory").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var memory: some View {
        Section {
            Toggle(
                "Use recent messages",
                isOn: Binding(
                    get: { channel.usesRecentMessages }, set: { store.setContext($0) })
            )
            if channel.usesRecentMessages && !channel.turns.isEmpty {
                NavigationLink("Review recent context") { ContextReview() }
            }
        } footer: {
            Text(
                "Up to six earlier requests and their answers can go to OpenAI, including what Blot has written so far."
            )
        }
        Section {
            Toggle(
                "Share answers with other channels",
                isOn: Binding(
                    get: { channel.sharingGrant != nil }, set: store.setSharing)
            )
        } footer: {
            Text("Nothing is sent until you select an answer and send a message.")
        }
    }

    private func perform(_ action: ChannelAction) {
        switch action {
        case .archive:
            if let check = channel.repositoryCheck {
                if check.active { store.endRepositoryCheck(check.id) }
                ReminderDelegate.clearCheck(check.id)
            }
            if let watch = channel.docsWatch {
                do {
                    try store.changeDocsWatch(
                        .stop, channel: watch.channel, owner: store.state.owner, expected: watch)
                } catch {
                    issue = error.localizedDescription
                    return
                }
            }
            store.channel.onReturn = nil
            store.channel.archived = true
            store.channel.pinned = false
            store.open(store.state.channels[0].id)
            close()
        case .clear, .delete:
            if store.erase(action == .clear ? .clear : .delete, in: channel.id) { close() }
        }
    }

    private func confirmationMessage(_ action: ChannelAction) -> String {
        if action == .archive {
            return
                "This channel moves to Archive in the sidebar. Reminders keep working. You can bring it back any time."
        }
        let browserWarning =
            channel.snapshotJob != nil && channel.snapshotProgress?.preview == nil
            ? " The browser on your computer can still run. Stop it first or keep the job ID." : ""
        return
            "Stop work on this iPhone and erase this channel’s messages, drafts, saved workers, shortcuts, evidence, notes and preferences? Data already sent to other services remains."
            + sync.erasureNote + browserWarning
    }
}

private struct WritingPreferenceRow: View {
    @EnvironmentObject private var store: Store
    let open: (UUID) -> Void
    @Binding var adding: Bool
    @State private var draft: String?
    @State private var issue: String?
    @State private var forgetting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Writing preference").font(.footnote).foregroundStyle(.secondary)
            if draft != nil || adding {
                TextField(
                    "Writing preference for this channel",
                    text: Binding(get: { draft ?? "" }, set: { draft = $0 }), axis: .vertical)
                Text(WritingPreference.scope(store.channel.name) + " " + WritingPreference.limit)
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("Cancel") {
                        adding = false
                        draft = nil
                        issue = nil
                    }
                    Spacer()
                    Button("Save") { save(draft ?? "") }
                        .disabled((draft ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else if forgetting {
                Text("Forget this writing preference?")
                HStack {
                    Button("Cancel") { forgetting = false }
                    Spacer()
                    Button("Forget", role: .destructive) { save("") }
                }
            } else {
                HStack {
                    Text(store.channel.preference)
                    Spacer()
                    Menu {
                        Button("Edit", systemImage: "pencil") { draft = store.channel.preference }
                        Button("Forget", systemImage: "trash", role: .destructive) { forgetting = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                    }.accessibilityLabel("Writing preference options")
                }
            }
            if let source = store.channel.preferenceSource {
                Button("View original correction", systemImage: "arrow.turn.up.left") { open(source) }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(.secondary) }
        }
        .buttonStyle(.borderless)
        .deferReminderNavigation(while: adding || draft != nil || forgetting)
    }

    private func save(_ value: String) {
        do {
            try store.setChannelPreference(value)
            adding = false
            draft = nil
            issue = nil
            forgetting = false
        } catch { issue = error.localizedDescription }
    }
}

private struct ContextReview: View {
    @EnvironmentObject private var store: Store
    private var window: [Turn] {
        store.channel.contextWindow().filter {
            !store.channel.contextWorkers(in: $0, includeWriting: true).isEmpty
        }
    }

    var body: some View {
        List {
            Section {
                Text(
                    "For a new question now, Blot can include the exchanges selected below. This list changes as tasks finish. Replies use the window before their original request."
                )
                Text(
                    "Excluding an exchange keeps its transcript and explicit sharing options. Later answers may quote it."
                )
            }.font(.subheadline).foregroundStyle(.secondary)
            if window.isEmpty {
                Text("No available exchanges in the last six requests.").foregroundStyle(.secondary)
            }
            ForEach(window.reversed()) { turn in
                Section {
                    Toggle(
                        isOn: Binding(
                            get: { turn.omitFromContext != true },
                            set: { store.setContext($0, for: turn.id) })
                    ) {
                        Text(turn.prompt).lineLimit(3)
                    }
                    ForEach(store.channel.contextWorkers(in: turn, includeWriting: true)) { worker in
                        DisclosureGroup(turn.workers.count == 1 ? "Review exchange" : worker.title) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(worker.contextRequest).textSelection(.enabled)
                                Divider()
                                Text(worker.contextAnswer).textSelection(.enabled)
                                if worker.answer != worker.contextAnswer {
                                    Text("Only the first 6,000 characters are included.").font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }.padding(.vertical, 8)
                        }
                    }
                } header: {
                    Text(turn.date.formatted(date: .abbreviated, time: .shortened))
                }
            }
        }.navigationTitle("Recent context").navigationBarTitleDisplayMode(.inline)
    }
}

struct SavedDraftReview: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let item: SavedDraft
    let channel: UUID
    let owner: UUID?
    let close: () -> Void
    @State private var deleting = false
    @State private var issue: String?

    private var available: Bool {
        store.state.owner == owner && channel == store.channel.id && !store.identityMismatch
            && store.channel.savedDrafts?.contains(item) == true
    }

    var body: some View {
        List {
            if available {
                Section {
                    Text(item.text).textSelection(.enabled)
                    if item.followUps?.changed == true {
                        Label(
                            "Review changed follow-ups before sending.",
                            systemImage: "calendar.badge.exclamationmark"
                        )
                        .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Opening moves this draft to the composer. Nothing sends automatically.")
                }
                let saving = store.draftToSave(in: channel)
                if saving != nil || store.canRevisit {
                    Button(
                        saving == nil ? "Open draft" : "Set current draft aside and open",
                        systemImage: "pencil"
                    ) {
                        if apply(.open(item, saving: saving)) { close() }
                    }
                } else {
                    Text("Finish your reply or remove attachments and review options before opening a draft.")
                        .foregroundStyle(.secondary)
                }
                Button("Delete draft", systemImage: "trash", role: .destructive) { deleting = true }
            } else {
                ContentUnavailableView("Draft unavailable", systemImage: "tray")
            }
            if let issue { Text(issue).foregroundStyle(.secondary) }
        }
        .navigationTitle("Saved draft").navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete saved draft?", isPresented: $deleting) {
            Button("Delete", role: .destructive) {
                if apply(.delete(item)) { dismiss() }
            }
        }
    }

    private func apply(_ action: Store.DraftAction) -> Bool {
        do {
            try store.changeDraft(action, in: channel, owner: owner)
            return true
        } catch {
            issue = error.localizedDescription
            return false
        }
    }
}

struct SavedComparisonPage: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let file: Passage
    let channel: UUID
    let owner: UUID?
    @State private var deleting = false
    @State private var issue: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Only used to compare copies of this address in this channel.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Forget saved copy", role: .destructive) { deleting = true }
                    .confirmationDialog(
                        "Remove this comparison copy from your iPhone?",
                        isPresented: $deleting, titleVisibility: .visible
                    ) {
                        Button("Forget saved copy", role: .destructive) {
                            do {
                                try store.forgetComparison(file, in: channel, owner: owner)
                                dismiss()
                            } catch { issue = error.localizedDescription }
                        }
                    }
                if let issue { Text(issue) }
                AttachmentContent(file: file)
            }.padding()
        }
        .navigationTitle("Saved page").navigationBarTitleDisplayMode(.inline)
    }
}

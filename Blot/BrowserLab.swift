import SwiftUI

#if DEBUG || targetEnvironment(simulator)
    private struct ComputerPairing: View {
        @Environment(\.dismiss) private var dismiss
        let expected: SnapshotJob?
        let articles: [String]
        let accept: (LocalBrowserGrant) -> Bool
        @State private var host = ""
        @State private var code = ""
        @State private var scan: LocalBrowserGrant.Scan?
        @State private var scanning = false
        @State private var choice: LocalBrowserGrant?
        @State private var title = ""
        @State private var issue: String?
        @State private var contacting = false
        @State private var task: Task<Void, Never>?

        var body: some View {
            NavigationStack {
                Form {
                    if let choice {
                        if title.isEmpty && !articles.isEmpty {
                            Section("From this draft") {
                                ForEach(articles, id: \.self) { address in
                                    Button {
                                        title = address
                                    } label: {
                                        Text(verbatim: address).multilineTextAlignment(.leading)
                                            .privacySensitive()
                                    }.accessibilityHint("Fill in this address for review. Nothing is sent.")
                                }
                            }
                        }
                        Section {
                            TextField("Article title or link", text: $title, axis: .vertical)
                                .lineLimit(1...4).autocorrectionDisabled()
                                .textInputAutocapitalization(.sentences)
                            if let address = BrowserSource.article(title) {
                                Text(verbatim: address).font(.footnote).foregroundStyle(.secondary)
                                Button("Choose article") {
                                    do {
                                        let selected = try choice.selectingArticle(title)
                                        if accept(selected) {
                                            dismiss()
                                        } else {
                                            issue = "Reopen the original channel and pair again."
                                        }
                                    } catch {
                                        issue = "Check the title or request a fresh invitation."
                                    }
                                }
                            } else if !title.isEmpty {
                                Text(
                                    "Use a plain article title or a direct English Wikipedia link without a query or section."
                                )
                                .font(.footnote).foregroundStyle(.secondary)
                            }
                        } header: {
                            Label("English Wikipedia", systemImage: "book")
                        } footer: {
                            Text(
                                "Choose one article. Blot will ask before sending the address to your computer. Redirects can’t be followed."
                            )
                        }
                    } else {
                        Section {
                            if let scan {
                                Label(scan.host, systemImage: "desktopcomputer").font(.headline)
                                if expected == nil {
                                    Text(scan.id.uuidString.lowercased()).font(.footnote).foregroundStyle(
                                        .secondary)
                                }
                                LabeledContent("Code expires") {
                                    Text(Date(timeIntervalSince1970: Double(scan.expires)), style: .time)
                                }
                                Button("Enter manually") { self.scan = nil }
                            } else {
                                #if DEBUG
                                    if PairingCamera.supported {
                                        Button("Scan invitation", systemImage: "qrcode.viewfinder") {
                                            issue = nil
                                            task?.cancel()
                                            task = Task { @MainActor in
                                                let available = await PairingCamera.available()
                                                guard !Task.isCancelled, !contacting else { return }
                                                if available {
                                                    scanning = true
                                                } else {
                                                    issue =
                                                        "Camera unavailable. Enter the name and code manually."
                                                }
                                            }
                                        }
                                    }
                                #endif
                                if let computer = expected?.computer {
                                    Text(computer).textSelection(.enabled)
                                } else {
                                    TextField("Computer name ending in .ts.net", text: $host)
                                        .keyboardType(.URL).textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                                SecureField("Eight-digit code", text: $code).keyboardType(.numberPad)
                            }
                        } footer: {
                            Text(
                                scan == nil
                                    ? "Use only the name and code shown on your own computer. The code goes to that address over HTTPS. Your conversation stays here."
                                    : "Check the computer name and job ID against your terminal. Connecting sends the one-time code to this computer."
                            )
                        }
                        .disabled(contacting)
                        if let expected {
                            Section("Resume this job on your computer") {
                                Text(expected.id.uuidString.lowercased()).textSelection(.enabled)
                                Text(expected.address)
                            }
                        }
                        Section {
                            if contacting {
                                ProgressView("Connecting…")
                            } else {
                                Button(
                                    expected == nil ? "Connect" : "Reconnect and check status",
                                    action: connect
                                )
                                .disabled(
                                    scan == nil && (code.count != 8 || (expected?.computer ?? host).isEmpty))
                            }

                        } footer: {
                            Text(
                                "Access lasts up to ten minutes or until you close Blot. You’ll review any new page before the computer reads it."
                            )
                        }
                    }
                    if let issue { Text(issue).foregroundStyle(.secondary) }
                }
                .navigationTitle("Private browser").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            task?.cancel()
                            dismiss()
                        }
                    }
                }
            }
            #if DEBUG
                .fullScreenCover(isPresented: $scanning) {
                    NavigationStack {
                        PairingCamera { payload in
                            guard scanning else { return }
                            scanning = false
                            guard let payload else {
                                issue = "Couldn’t scan the invitation. Enter the code manually."
                                return
                            }
                            do {
                                scan = try LocalBrowserGrant.Scan(payload, expected: expected)
                                code = ""
                                host = ""
                            } catch {
                                issue = "Check the computer and job, then scan a current Blot invitation."
                            }
                        }
                        .navigationTitle("Tap the job’s QR code")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Cancel") { scanning = false }
                            }
                        }
                    }
                }
            #endif
            .onDisappear { task?.cancel() }
        }

        private func connect() {
            guard !contacting else { return }
            let computer =
                expected?.computer ?? host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let digits = code
            let invitation = scan
            task?.cancel()
            scan = nil
            code = ""
            issue = nil
            contacting = true
            task = Task { @MainActor in
                defer { contacting = false }
                do {
                    let grant = try await LocalBrowserGrant.pair(
                        host: computer, code: digits, scan: invitation, expected: expected)
                    try Task.checkCancellation()
                    if grant.needsArticle, expected == nil {
                        choice = grant
                        return
                    }
                    guard accept(grant) else {
                        issue =
                            "This invitation doesn’t match the channel or saved job. Make a new one on your computer."
                        return
                    }
                    dismiss()
                } catch {
                    if !Task.isCancelled {
                        issue =
                            (error as? Problem)?.message
                            ?? "Check the private network and computer name, then request a fresh code."
                    }
                }
            }
        }
    }

    /// The operator supplies exactly one capability to this app launch.
    /// Never attach a page or send a message on completion.
    struct LocalBrowserControl: View {
        @EnvironmentObject private var store: Store
        @Environment(\.scenePhase) private var phase
        @Environment(\.dictating) private var dictating
        let privateConnection: Bool
        var destination: UUID? = nil
        @Binding var controls: SnapshotJob?
        private var visible: Bool { destination == nil || destination == store.channel.id }
        @State private var pairing = false
        @State private var pairedChannel: UUID?
        @State private var recoverAfterClose = false

        private var recoverable: SnapshotJob? {
            guard privateConnection, let destination, phase == .active, grant == nil, !pairing, !busy
            else { return nil }
            return store.recoverableBrowser(in: destination)
        }
        @State private var grant: LocalBrowserGrant?
        @State private var watching: UUID?
        @State private var reconnecting = false
        @State private var disconnected: UUID?
        @State private var retryDue: Date?

        private var pending: SnapshotJob? {
            guard phase == .active, !busy, let grant else { return nil }
            return store.pendingBrowser(grant)
        }

        @State private var checkedControls: UUID?
        @State private var reviewed: SnapshotJob?

        // Opening an independent job interrupts the long wait until its due
        // time so the sheet checks whether the computer still accepts Stop.
        private var watchID: String? {
            guard let grant, let job = pending else { return nil }
            let checking = job.independent == true && reviewed?.id == job.id
            return grant.connectionID.uuidString + (checking ? ".review" : ".watch")
        }

        @State private var inspecting = false
        @State private var later = false
        @State private var savedQuestion: DraftToSave?
        @State private var quietIfMatching = false
        @State private var readDate = Date()
        @State private var submitted = false
        @State private var busy = false
        @State private var failure: String?

        var body: some View {
            VStack(spacing: 0) {
                if !dictating, visible, privateConnection, !busy, !store.tour, !store.identityMismatch,
                    store.channel.importedPage == nil, store.channel.snapshotProgress?.preview == nil,
                    grant.flatMap(candidate) == nil || disconnected != nil
                        || (grant?.readOnly == true && store.channel.snapshotProgress?.step != .scheduled)
                        || (grant?.expires ?? 0) <= Date().timeIntervalSince1970
                {
                    if let recovery = store.channel.browserRecovery(owner: store.state.owner, now: .now) {
                        VStack(spacing: 3) {
                            Text(recovery.title).font(.subheadline.weight(.medium))
                            Text(recovery.detail).font(.footnote).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    } else if let job = store.channel.snapshotJob, let date = job.scheduledDate,
                        store.channel.snapshotProgress?.step == .scheduled
                    {
                        Label {
                            Text(
                                "Scheduled for "
                                    + date.formatted(.dateTime.month().day().hour().minute().timeZone()))
                        } icon: {
                            Image(systemName: "clock")
                        }
                        .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Button(
                        store.channel.snapshotJob == nil
                            ? "Connect private browser" : "Reconnect private browser",
                        systemImage: "desktopcomputer"
                    ) {
                        pairing = true
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                }
                if !dictating, visible, let grant, let job = candidate(grant) {
                    Button {
                        failure = nil
                        inspecting = false
                        recoverAfterClose = false
                        later = false
                        quietIfMatching = false
                        savedQuestion = nil
                        readDate = Date(
                            timeIntervalSince1970: floor(Date().timeIntervalSince1970 / 60) * 60 + 3600)
                        reviewed = job
                    } label: {
                        if let screen = store.channel.snapshotProgress?.screen {
                            let end = Date(timeIntervalSince1970: Double(screen.expires))
                            TimelineView(.explicit([Date.now, end].sorted())) { context in
                                Label(browserTitle(at: max(context.date, Date.now)), systemImage: "macbook")
                            }
                        } else {
                            TimelineView(.everyMinute) { time in
                                Label(browserTitle(at: max(time.date, Date.now)), systemImage: "macbook")
                            }
                        }
                    }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                } else if !dictating, !privateConnection, let job = store.channel.snapshotJob,
                    store.channel.snapshotProgress?.preview == nil
                {
                    Text("Reconnect the browser on your computer · " + job.id.uuidString.lowercased())
                        .font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
            .onChange(of: controls) { _, job in
                guard let job, visible, job.channel == store.channel.id else { return }
                controls = nil
                guard store.channel.snapshotJob == job, job.owner == store.state.owner,
                    store.channel.snapshotProgress?.preview == nil, !busy, !store.identityMismatch
                else {
                    store.issue = "Check the latest browser status. Nothing was stopped."
                    return
                }
                if let grant, candidate(grant) == job {
                    reviewed = job
                } else if privateConnection {
                    pairing = true
                } else {
                    store.issue = "Use the job ID on your computer to stop this browser."
                }
            }
            .sheet(isPresented: $pairing) {
                ComputerPairing(expected: store.channel.snapshotJob, articles: store.channel.draftArticles) {
                    invitation in
                    guard visible, !store.tour, !store.identityMismatch else { return false }
                    if let current = store.channel.snapshotJob {
                        guard !invitation.canStart, store.pendingBrowser(invitation) == current else {
                            return false
                        }
                    } else {
                        guard invitation.canStart, store.channel.importedPage == nil,
                            !store.state.channels.contains(where: { $0.snapshotJob?.id == invitation.id })
                        else { return false }
                    }
                    pairedChannel = store.channel.id
                    recoverAfterClose = false
                    submitted = !invitation.canStart
                    disconnected = nil
                    grant = invitation
                    return true
                }
            }
            .onAppear {
                guard !privateConnection, grant == nil else { return }
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("browser-grant.json")
                guard let data = try? Data(contentsOf: file) else { return }
                do {
                    try FileManager.default.removeItem(at: file)
                    grant = try JSONDecoder().decode(LocalBrowserGrant.self, from: data)
                } catch {
                    store.issue = "Reconnect the browser on your computer."
                }
            }
            .task(id: recoverable.map { $0.id.uuidString + (visible ? ".open" : ".away") }) {
                guard let job = recoverable, let ticket = await BrowserTickets.shared.savedTicket(job),
                    !Task.isCancelled, recoverable == job,
                    let saved = store.recoverBrowser(ticket, in: job.channel)
                else { return }
                pairedChannel = job.channel
                submitted = true
                grant = saved
            }
            .task(id: grant.map { $0.id.uuidString + String($0.expires) }) {
                guard privateConnection, let current = grant else { return }
                let remaining = current.expires - Date().timeIntervalSince1970
                if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
                guard !Task.isCancelled, grant?.id == current.id, grant?.expires == current.expires else {
                    return
                }
                reviewed = nil
                grant = nil
                pairedChannel = nil
            }
            .onChange(of: reviewed?.id) { _, id in
                if id == nil { checkedControls = nil }
            }
            .task(id: watchID) {
                checkedControls = nil
                retryDue = nil
                guard let job = pending, let grant else { return }
                submitted = true
                watching = job.id
                reconnecting = false
                disconnected = nil
                failure = nil
                defer { if !Task.isCancelled { watching = nil } }
                do {
                    let reviewing = reviewed?.id == job.id
                    _ = try await store.followBrowser(
                        grant, job: job,
                        checked: {
                            if reviewing && reviewed?.id == job.id { checkedControls = grant.connectionID }
                        },
                        reconnecting: { retrying in reconnecting = retrying },
                        waitingForDue: { due in
                            checkedControls = nil
                            retryDue = due
                        })
                } catch {
                    if !Task.isCancelled, store.pendingBrowser(grant) == job {
                        disconnected = job.id
                        failure = "Reconnect your computer and check this job again."
                    }
                }
            }
            .onChange(of: store.channel.snapshotProgress?.preview != nil) { _, ready in
                if ready { reviewed = nil }
            }
            .onChange(of: store.channel.id) { _, _ in
                reviewed = nil
                pairing = false
            }
            .sheet(item: $reviewed) { proposed in
                if let grant {
                    let job =
                        store.channel.snapshotJob.flatMap { $0.id == proposed.id ? $0 : nil } ?? proposed
                    browserDetails(grant, job: job)
                }
            }
        }

        @ViewBuilder private func startOptions(_ grant: LocalBrowserGrant, job: SnapshotJob) -> some View {
            let deadline = grant.returnDeadline(for: later ? Int(readDate.timeIntervalSince1970) : nil)
            if let draft = store.draftToSave(in: job.channel), store.channel.archived != true {
                Toggle(
                    "Save question with this read",
                    isOn: Binding(
                        get: { savedQuestion == draft },
                        set: { savedQuestion = $0 ? draft : nil }))
                if savedQuestion == draft {
                    Text(verbatim: draft.text)
                    Text(
                        "This frees the composer. Only the page address goes to your computer. The question stays in Saved Drafts until you open it."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if grant.allowInspection == true && !later {
                Toggle("Choose a screen", isOn: $inspecting)
                if inspecting {
                    Text(
                        "Scroll the saved page for up to four minutes. Hand it back to keep one image on this iPhone. Links and forms stay off."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if grant.allowLater == true && !inspecting {
                Toggle("Read later", isOn: $later)
                    .onChange(of: later) { _, _ in
                        recoverAfterClose = false
                        quietIfMatching = false
                    }
                if later {
                    DatePicker(
                        "Read once", selection: $readDate,
                        in: Date.now...Date.now.addingTimeInterval(86400),
                        displayedComponents: [.date, .hourAndMinute])
                    Text(
                        grant.independent == true
                            ? "Keep your computer awake. This one read continues after Blot and the pairing terminal close. Stop it with the job ID on your computer. Reads over a minute late are skipped."
                            : "Keep the computer awake and the host open. Blot can close. A read missed by more than a minute is skipped."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if let saved = store.channel.comparisonPage?.source, saved.address == job.address,
                        saved.canCompareQuietly, saved.fetched < readDate
                    {
                        Toggle("Keep matching reads quiet", isOn: $quietIfMatching)
                        if quietIfMatching {
                            Text(
                                "If the saved title and text match, keep the result here and skip “Needs you”. Images aren’t compared."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    if readDate.timeIntervalSince1970 >= grant.expires
                        && !(recoverAfterClose && deadline != nil)
                    {
                        Text(
                            "Access expires before this read. Use the job ID on your computer or pair again after the host closes."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if grant.supportsRecovery
                && (!later || deadline != nil || readDate.timeIntervalSince1970 < grant.expires)
            {
                Toggle("Reconnect after closing", isOn: $recoverAfterClose)
                if recoverAfterClose {
                    let until = Date(timeIntervalSince1970: deadline ?? grant.expires).formatted(
                        .dateTime.month().day().hour().minute().timeZone())
                    Text(
                        "Reopening Blot in any channel checks this job. Read-only access stays in Keychain until \(until)."
                    )
                    .font(.footnote).foregroundStyle(.secondary)
                    if later && grant.independent == true {
                        Text(
                            "Leave the pairing terminal open or choose “keep” if offered there. With background access, use your computer to stop the read."
                        )
                        .font(.footnote).foregroundStyle(.secondary)
                    }
                    if deadline != nil {
                        let end = Date(timeIntervalSince1970: grant.expires).formatted(
                            date: .omitted, time: .shortened)
                        Text("After \(end), use the job ID on your computer to stop the read.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            let scheduleTitle = grant.independent == true ? "Schedule independent read" : "Schedule one read"
            Button(later ? scheduleTitle : "Read on my computer") {
                perform(.start, grant, job)
            }.disabled(later && readDate <= Date.now)
        }

        private func pausedBrowser(_ screen: BrowserScreen, _ grant: LocalBrowserGrant, _ job: SnapshotJob)
            -> some View
        {
            Section {
                BrowserImage(frame: screen.viewport)
                if !screen.excerpt.isEmpty {
                    DisclosureGroup("Nearby page text") {
                        Text(verbatim: screen.excerpt).font(.callout).textSelection(.enabled)
                    }
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    if !screen.allows(.finish, now: context.date) {
                        Text("The pause ended. Check status before continuing.")
                    } else if grant.readOnly || grant.allowInspection != true {
                        Text(
                            "Reconnect with screen controls enabled on your computer to scroll or hand back.")
                    } else {
                        VStack(spacing: 12) {
                            HStack {
                                Button("Up", systemImage: "arrow.up") {
                                    perform(.check, grant, job, control: (.up, screen))
                                }.disabled(!screen.allows(.up, now: context.date))
                                Button("Down", systemImage: "arrow.down") {
                                    perform(.check, grant, job, control: (.down, screen))
                                }.disabled(!screen.allows(.down, now: context.date))
                            }.buttonStyle(.bordered)
                            Button("Hand back this screen") {
                                perform(.check, grant, job, control: (.finish, screen))
                            }.buttonStyle(.borderedProminent)
                            HStack {
                                Text("Time left")
                                Text(Date(timeIntervalSince1970: Double(screen.expires)), style: .timer)
                                    .monospacedDigit()
                            }.font(.caption).foregroundStyle(.secondary)
                        }.controlSize(.large).disabled(busy || store.channel.snapshotStopPending != nil)
                    }
                }
            } header: {
                Text("Browser paused")
            } footer: {
                Text(
                    "Hand back to review the page. If the saved screen matches, you can attach just the nearby text. Nothing is sent yet."
                )
            }
        }

        private func browserDetails(_ grant: LocalBrowserGrant, job: SnapshotJob) -> some View {
            NavigationStack {
                List {
                    if store.channel.snapshotJob == job, let screen = store.channel.snapshotProgress?.screen {
                        pausedBrowser(screen, grant, job)
                    }
                    Section {
                        if let computer = job.computer {
                            Text(computer).font(.headline)
                            Text("Uses that computer’s resources. No ChatGPT plan usage.")
                        }
                        Text(job.address).textSelection(.enabled)
                        Label(store.channel.name, systemImage: "number")
                    } header: {
                        Text("Public page")
                    } footer: {
                        Text(
                            "Your computer fetches this page once. An isolated browser reads the saved HTML without scripts or sign-in. Your draft stays here. Review the result before sharing it with ChatGPT."
                        )
                    }
                    Section {
                        if busy {
                            ProgressView("Contacting your computer…")
                        } else if store.channel.snapshotJob == job {
                            if let progress = store.channel.snapshotProgress {
                                if progress.step == .waiterStopped, let date = job.scheduledDate {
                                    Label("Scheduled read paused", systemImage: "pause.circle")
                                    Text(date, format: .dateTime.month().day().hour().minute().timeZone())
                                    Text(
                                        "The computer stopped waiting for this page. Before the scheduled time, restore the original job on your computer. Then check status here."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                if progress.step == .scheduled, let date = job.scheduledDate {
                                    LabeledContent("Scheduled for") {
                                        Text(
                                            date,
                                            format: .dateTime.month().day().hour().minute().timeZone()
                                        )
                                    }
                                    if job.quietIfMatching == true, store.channel.comparisonPage != nil {
                                        Text("Matching title and text will stay out of Needs you.")
                                            .font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Text(
                                        job.independent == true
                                            ? "Keep your computer awake. The read continues after pairing closes. If you can’t reconnect, use this job ID on your computer."
                                            : "Keep the computer awake and the host open. Check back after the scheduled time."
                                    )
                                    .font(.footnote).foregroundStyle(.secondary)
                                }
                                LabeledContent(
                                    progress.step == .scheduled || progress.step == .waiterStopped
                                        || progress.screen != nil
                                        || progress.handback != nil
                                        ? "Last confirmed"
                                        : (progress.step == .running || progress.step == .handedBack
                                            ? "Last seen running" : "Accepted")
                                ) {
                                    Text(progress.confirmed, style: .relative)
                                }
                            } else {
                                Text("Start unconfirmed")
                            }
                            if store.channel.snapshotStopPending == job.id {
                                Text("Stop unconfirmed. The browser may still be running.")
                            } else if store.channel.snapshotProgress?.handback != nil {
                                Text(
                                    "Handback unconfirmed. Check status to see whether the browser is still paused."
                                )
                            }
                            if let retryDue, watching == job.id, pending == job {
                                Text(
                                    "While open, Blot will check again on \(retryDue.formatted(.dateTime.month().day().hour().minute()))."
                                )
                                .foregroundStyle(.secondary)
                                Button("Check now") { perform(.check, grant, job) }
                            } else if watching == job.id && pending == job
                                && (reconnecting
                                    || (store.channel.snapshotProgress?.step != .scheduled
                                        && store.channel.snapshotProgress?.screen == nil))
                            {
                                ProgressView(reconnecting ? "Reconnecting…" : "Checking for updates…")
                            } else {
                                Button("Check status") { perform(.check, grant, job) }
                            }
                            if grant.readOnly {
                                LabeledContent("Read-only until") {
                                    Text(
                                        Date(timeIntervalSince1970: grant.expires),
                                        format: .dateTime.month().day().hour().minute().timeZone())
                                }
                                Text("Use the job ID on your computer to stop this browser.")
                                    .foregroundStyle(.secondary)
                                Button("Forget saved access") {
                                    Task {
                                        let removed = await BrowserTickets.shared.forget(job)
                                        guard self.grant?.id == job.id, self.grant?.readOnly == true
                                        else { return }
                                        guard removed else {
                                            failure =
                                                "Couldn’t remove saved access. Unlock your iPhone and try again."
                                            return
                                        }
                                        reviewed = nil
                                        self.grant = nil
                                        pairedChannel = nil
                                    }
                                }
                            } else if store.browserIsReadOnly(grant) {
                                Label("Read-only access", systemImage: "lock")
                                Text("Pairing ended. Use the job ID on your computer to stop this read.")
                                    .foregroundStyle(.secondary)
                            } else if store.channel.snapshotStopPending == nil {
                                if job.independent != true
                                    || (checkedControls == grant.connectionID && disconnected != job.id)
                                {
                                    Button("Stop browser", role: .destructive) {
                                        perform(.stop, grant, job)
                                    }
                                } else if disconnected != job.id && retryDue == nil {
                                    ProgressView("Checking controls…")
                                }
                            }
                        } else if !submitted && grant.canStart {
                            startOptions(grant, job: job)
                        }
                        if let notice = store.channel.snapshotFailure, notice.job == job {
                            Text(notice.reason.message)
                        } else if let failure {
                            Text(failure).foregroundStyle(.secondary)
                        }
                    } footer: {
                        Text(job.id.uuidString.lowercased()).textSelection(.enabled)
                    }
                }
                .navigationTitle("Browser").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { reviewed = nil }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }

        private func browserTitle(at now: Date) -> String {
            if busy { return "Contacting your computer…" }
            if store.channel.snapshotJob == nil { return "Read a page on your computer" }
            if let job = store.channel.snapshotJob {
                if store.channel.snapshotStopPending == job.id { return "Stop unconfirmed · Check browser" }
                if store.channel.snapshotProgress?.handback != nil {
                    return "Handback unconfirmed · Check browser"
                }
                if disconnected == job.id { return "Status unavailable · Check browser" }
                if let retryDue, watching == job.id, pending == job {
                    return "Status unavailable · Checking again "
                        + retryDue.formatted(.relative(presentation: .numeric))
                }
                if reconnecting && watching == job.id && pending == job {
                    return "Reconnecting to your computer…"
                }
                if store.channel.snapshotProgress?.step == .waiterStopped {
                    return "Scheduled read paused · Check computer"
                }
                if let recovery = store.channel.browserRecovery(owner: store.state.owner, now: now) {
                    return recovery.title
                }
                if store.channel.snapshotProgress?.step == .scheduled, let date = job.scheduledDate {
                    if date <= now { return "Read due · Awaiting confirmation" }
                    return "Scheduled · " + date.formatted(date: .abbreviated, time: .shortened)
                }
                if let screen = store.channel.snapshotProgress?.screen {
                    return screen.allows(.finish, now: now)
                        ? "Choose a browser screen" : "Screen expired · Check status"
                }
                if let handoff = store.channel.browserHandoff(owner: store.state.owner, now: now) {
                    return handoff
                }
                if watching == job.id && pending == job {
                    return "Reading on your computer…"
                }
            }
            return store.channel.snapshotProgress == nil
                ? "Check browser on computer" : "Browser on computer · Check status"
        }

        private func candidate(_ grant: LocalBrowserGrant) -> SnapshotJob? {
            guard visible, !privateConnection || pairedChannel == store.channel.id,
                !store.identityMismatch, !store.tour, store.channel.importedPage == nil,
                store.channel.snapshotProgress?.preview == nil,
                BrowserSource.supports(grant.url)
            else { return nil }
            let job = SnapshotJob(
                id: grant.id, address: grant.url, channel: store.channel.id, owner: store.state.owner,
                computer: grant.host)
            if let current = store.channel.snapshotJob {
                return store.pendingBrowser(grant) == current ? current : nil
            }
            guard grant.canStart, !submitted,
                !store.state.channels.contains(where: { $0.snapshotFailure?.job.id == job.id }),
                !store.state.channels.contains(where: { $0.snapshotJob?.id == job.id })
            else { return nil }
            return job
        }

        private func perform(
            _ action: LocalBrowserGrant.Action, _ grant: LocalBrowserGrant, _ job: SnapshotJob,
            control: (BrowserScreen.Command, BrowserScreen)? = nil
        ) {
            guard !busy, candidate(grant) == job else { return }
            var submission = job
            if action == .start && inspecting { submission.inspection = true }
            if action == .start && later {
                submission.scheduledFor = Int(readDate.timeIntervalSince1970)
                submission.independent = grant.independent == true ? true : nil
                if quietIfMatching, let saved = store.channel.comparisonPage?.source,
                    saved.address == job.address, saved.canCompareQuietly, saved.fetched < readDate
                {
                    submission.quietIfMatching = true
                }
            }
            let job = submission
            let question = action == .start ? savedQuestion : nil
            let recover =
                recoverAfterClose
                && (grant.returnDeadline(for: job.scheduledFor) != nil
                    || Double(job.scheduledFor ?? 0) < grant.expires)
            busy = true
            failure = nil
            Task {
                defer { busy = false }
                do {
                    let outcome = try await store.localBrowser(
                        grant, job: job, action: action, recoverAfterClose: recover, control: control,
                        question: question)
                    submitted = true
                    switch outcome {
                    case .ready: reviewed = nil
                    case .interrupted: failure = "The browser stopped. Your draft is saved."
                    case .unavailable: failure = "The computer couldn’t read this page."
                    case .missed: failure = "The computer missed this read."
                    case .accepted, .running, .scheduled, .waiterStopped, .inspecting: break
                    }
                } catch {
                    if store.state.channels.contains(where: { $0.snapshotJob == job }) {
                        submitted = true
                    }
                    failure =
                        (error as? Problem)?.message
                        ?? "Couldn’t reach your computer. Reconnect and check the same job."
                }
            }
        }
    }
#endif

struct BrowserNotice: View {
    @EnvironmentObject private var store: Store
    let notice: SnapshotFailure

    @State private var recovery: Store.BrowserQuestionRecovery?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            message
            if let review = store.browserQuestionRecovery(notice) {
                Button("Reopen saved question…", systemImage: "text.bubble") {
                    recovery = review
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
        }
        .alert(
            "Reopen saved question?",
            isPresented: Binding(
                get: { recovery != nil }, set: { if !$0 { recovery = nil } }
            ), presenting: recovery
        ) { review in
            Button(review.saving == nil ? "Open as draft" : "Save draft and open") {
                do { try store.restoreBrowserQuestion(review) } catch {
                    store.issue = error.localizedDescription
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { review in
            Text(
                verbatim: review.question.text + "\n\n"
                    + (review.saving == nil ? "" : "Your current draft will move to Saved Drafts. ")
                    + "This clears the notice. Nothing will be sent or fetched.")
        }
    }

    private var message: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(notice.reason.message).font(.subheadline.weight(.medium))
                Text(verbatim: notice.job.address)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    .accessibilityLabel(notice.job.address)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button {
                do { try store.dismissBrowserFailure(notice) } catch {
                    store.issue = error.localizedDescription
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Dismiss browser notice")
        }
    }
}

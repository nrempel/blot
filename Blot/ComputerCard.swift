import SwiftUI

/// Hosted computer work for one channel, inline below its conversation.
struct ComputerTasks: View {
    @EnvironmentObject private var store: Store
    let channel: Channel

    var body: some View {
        if let computers = store.computers {
            ForEach(channel.shownComputerTasks) { task in
                ComputerCard(
                    task: task, computers: computers, folder: store.computerFolder, channel: channel.id)
            }
            ComputerJobs(channel: channel)
        }
    }
}

private struct ComputerCard: View {
    let task: ComputerTask
    @ObservedObject var computers: ComputerCenter
    let folder: ComputerFolder
    let channel: UUID
    @State private var busy = false
    @State private var stopping = false
    @State private var confirmingStop = false

    private var source: String {
        task.testServer == true ? "Test server on this Mac · not OpenAI" : task.environment.label
    }

    private func run(_ work: @escaping () async -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            await work()
            busy = false
        }
    }

    private var runningOnOpenAI: Bool {
        task.taskKind == .keepGoing && task.state == .working && task.creation == .confirmed
            && task.session != nil && !stopping && task.stopRequested != true
    }

    private var statusTitle: String {
        if stopping || (task.stopRequested == true && !task.settled) { return "Stopping…" }
        if task.failed { return "Stopped · Failed" }
        if runningOnOpenAI { return "Working · on OpenAI · your API key" }
        return task.state.rawValue
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "desktopcomputer").accessibilityHidden(true)
                    Text(statusTitle)
                        .font(.headline).accessibilityIdentifier("computer-state")
                    if task.state == .working || busy { ProgressView().controlSize(.small) }
                }
                if task.taskKind == .computer {
                    Text(source).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("computer-source")
                }
            }
            if !task.settled, task.session != nil, task.testServer != true, task.environment.isHosted,
                task.taskKind == .computer
            {
                Text("Runs in OpenAI’s cloud while Blot is closed.").font(.footnote).foregroundStyle(
                    .secondary)
            }
            Text(task.prompt).font(.subheadline)
            if let connections = task.connections, !connections.isEmpty {
                Text(
                    "Can read from " + connections.map { $0.host + " · " + $0.label }.joined(separator: ", ")
                )
                .font(.footnote).foregroundStyle(.secondary)
                .accessibilityIdentifier("computer-connections")
            }
            if task.note != task.state.rawValue && task.note != statusTitle {
                Text(task.note).font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("computer-note")
            }
            if task.state == .working && !stopping && task.stopRequested != true {
                // A quiet stream must not look like progress.
                HStack(spacing: 4) {
                    Text("Last confirmed")
                    Text(task.updated, style: .relative)
                    Text("ago")
                }.font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(task.actions) { action in
                ComputerRequest(task: task, action: action, busy: busy) { reply in
                    run { await computers.respond(task.id, action: action, reply: reply) }
                }
            }
            if !task.unchecked.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Couldn’t check").font(.subheadline.weight(.semibold))
                    ForEach(task.unchecked, id: \.self) { Text("• " + $0).font(.footnote) }
                }.accessibilityIdentifier("computer-unchecked")
            }
            if !task.answer.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(task.state == .ready ? "Answer · untrusted" : "Partial result · untrusted")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(task.answer).textSelection(.enabled).accessibilityIdentifier("computer-answer")
                }
            }
            evidence
            controls
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("computer-card")
    }

    @ViewBuilder private var evidence: some View {
        let shots = task.steps.compactMap { step in
            step.shot.flatMap { folder.url($0, task: task.id) }.map { (step, $0) }
        }
        if task.session != nil || !task.approvedOrigins.isEmpty || !task.cited.isEmpty || !task.steps.isEmpty
            || !task.files.isEmpty || task.connections?.isEmpty == false
        {
            DisclosureGroup("How this was made · untrusted") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(source).font(.footnote)
                    Text(
                        "Blot asks it only to read. Once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t confirm nothing was submitted, bought or posted there."
                    ).font(.footnote)
                    if let spent = task.spent, spent > 0 {
                        Text(
                            "OpenAI reports about $" + String(format: "%.2f", Double(spent) / 100) + " spent."
                        )
                        .font(.footnote)
                    } else if task.testServer != true {
                        Text(ComputerConfiguration.unreportedCost).font(.footnote)
                    }
                    if let connections = task.connections, !connections.isEmpty {
                        Text("Servers you let this task read from").font(.caption).foregroundStyle(.secondary)
                        ForEach(connections) { connection in
                            Text(connection.host + " · " + connection.tools.joined(separator: ", "))
                                .font(.footnote)
                        }
                        Text(
                            "OpenAI connected with the sign-in in your vault. Blot didn’t see the calls, so it can’t confirm which were made."
                        ).font(.footnote)
                    }
                    if !task.approvedOrigins.isEmpty {
                        Text("Sites you allowed for this task").font(.caption).foregroundStyle(.secondary)
                        ForEach(task.approvedOrigins, id: \.self) { Text($0).font(.footnote.monospaced()) }
                    }
                    if !task.cited.isEmpty {
                        Text("Pages the answer cites").font(.caption).foregroundStyle(.secondary)
                        ForEach(task.cited, id: \.self) { url in
                            Link(url.absoluteString, destination: url).font(.footnote).lineLimit(2)
                        }
                    }
                    if !task.steps.isEmpty {
                        Text("Browser steps OpenAI reported").font(.caption).foregroundStyle(.secondary)
                        ForEach(task.steps.suffix(12)) { step in
                            Text(
                                (step.title.isEmpty ? "Browser action" : step.title)
                                    + (step.status == "failed" ? " · failed" : "")
                            )
                            .font(.footnote)
                        }
                    }
                    if let last = shots.last, let image = UIImage(contentsOfFile: last.1.path) {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityLabel("Latest screenshot from the hosted browser")
                    }
                    if !task.files.isEmpty {
                        Text("Files").font(.caption).foregroundStyle(.secondary)
                        ForEach(task.files) { file in
                            if let saved = file.saved, let url = folder.url(saved, task: task.id) {
                                ShareLink(item: url) { Label(file.name, systemImage: "square.and.arrow.up") }
                            } else if task.remote != .deleted {
                                Button {
                                    run { await computers.download(task.id, file: file.id) }
                                } label: {
                                    Label(
                                        file.name + " · "
                                            + ByteCountFormatter.string(
                                                fromByteCount: Int64(file.bytes), countStyle: .file),
                                        systemImage: "arrow.down.circle")
                                }.disabled(busy)
                            } else {
                                Text(file.name + " · not saved before deletion").font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
            .font(.subheadline)
        }
    }

    @ViewBuilder private var controls: some View {
        if confirmingStop {
            // Asked in the card itself, so the question stays next to the task it is about.
            VStack(alignment: .leading, spacing: 8) {
                Text("Blot keeps the partial result and any files it can save, then deletes the session.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    Button("Stop and delete OpenAI’s session", role: .destructive) {
                        confirmingStop = false
                        stopping = true
                        // Never dropped because a reply is still sending.
                        let id = task.id
                        Task {
                            await computers.stop(id)
                            stopping = false
                        }
                    }.accessibilityIdentifier("computer-stop-confirm")
                    Button("Cancel") { confirmingStop = false }
                }
            }
            .font(.subheadline).buttonStyle(.borderless)
        } else {
            choices
        }
    }

    @ViewBuilder private var choices: some View {
        HStack(spacing: 16) {
            if task.state == .paused || task.state == .working {
                Button("Check again") { run { await computers.check(task.id) } }
                    .accessibilityIdentifier("computer-check")
            }
            if !task.settled || (task.session != nil && task.remote != .deleted) {
                Button(task.state == .ready ? "Delete from OpenAI" : "Stop", role: .destructive) {
                    confirmingStop = true
                }.accessibilityIdentifier("computer-stop")
            }
            if task.settled {
                Button("Remove card") { computers.remove(task.id) }
            }
        }
        .font(.subheadline).buttonStyle(.borderless).disabled(busy || stopping)
        if computers.canRepeat(task) {
            // On its own line so three controls never crowd one row.
            RepeatComputerAction(testServer: computers.testServer, inComposer: false) {
                computers.offer(task.id)
            }
            .font(.subheadline).buttonStyle(.borderless).disabled(busy || stopping)
            .accessibilityIdentifier("computer-repeat")
        }
    }
}

struct RepeatComputerAction: View {
    let testServer: Bool
    let inComposer: Bool
    let action: () -> Void

    var body: some View {
        if testServer {
            Button(
                inComposer ? "Repeat a computer task…" : "Do this every…",
                systemImage: "calendar.badge.clock", action: action)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(ComputerFailure.unsupportedScheduleLimit.message)
                    .font(.footnote).foregroundStyle(.secondary)
                Button(
                    inComposer ? "Run last computer task once…" : "Run once…",
                    systemImage: "arrow.clockwise", action: action)
            }
        }
    }
}

private struct ComputerRequest: View {
    let task: ComputerTask
    let action: ComputerAction
    let busy: Bool
    let reply: (ComputerReply) -> Void
    @State private var values = [String: String]()
    @State private var option: String?
    @State private var answer = ""

    private var familiar: Bool {
        guard action.validOrigin, let origin = action.origin else { return false }
        return task.approvedOrigins.contains(origin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch action.kind {
            case .origin:
                Text("Allow the hosted browser to open this site?").font(.subheadline.weight(.semibold))
                Text(action.origin ?? "").font(.body.monospaced()).textSelection(.enabled)
                    .accessibilityIdentifier("computer-origin")
                if let reason = action.reason {
                    Text("Agent’s reason (untrusted): " + reason).font(.footnote).foregroundStyle(.secondary)
                }
                if !action.validOrigin {
                    Text("This isn’t a plain website address, so it can only be denied.").font(.footnote)
                }
                Text(
                    "Blot asks it only to read. Once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t block a form, purchase or post there. This allows the site for this task only."
                ).font(.footnote).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 8) {
                    if action.validOrigin {
                        Button("Allow once") { reply(.origin(approve: true)) }
                            .accessibilityIdentifier("computer-allow-once")
                    }
                    Button("Deny", role: .destructive) { reply(.origin(approve: false)) }
                        .accessibilityIdentifier("computer-deny")
                }
            case .signIn:
                Text("The site asks you to sign in").font(.subheadline.weight(.semibold))
                Text(action.origin ?? "Unknown site").font(.body.monospaced())
                if let reason = action.reason {
                    Text("Agent’s reason (untrusted): " + reason).font(.footnote).foregroundStyle(.secondary)
                }
                if familiar {
                    Text(
                        "What you type goes to OpenAI’s hosted browser for this site only. Blot never saves it. OpenAI expires this request after five minutes."
                    ).font(.footnote).foregroundStyle(.secondary)
                    let options = action.options ?? []
                    if options.count > 1 {
                        Picker("Method", selection: $option) {
                            ForEach(options) { Text($0.label).tag(Optional($0.id)) }
                        }
                    }
                    let chosen = options.first { $0.id == option }
                    ForEach((action.fields ?? []).filter { chosen == nil || chosen!.fields.contains($0.id) })
                    {
                        field in
                        let text = Binding(
                            get: { values[field.id] ?? "" }, set: { values[field.id] = $0 })
                        if field.secret {
                            SecureField(field.label, text: text).textContentType(.oneTimeCode)
                        } else {
                            TextField(field.label, text: text).textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                } else {
                    Text("You haven’t allowed this site in this task, so Blot only offers to decline.")
                        .font(.footnote)
                }
                HStack(spacing: 16) {
                    if familiar {
                        Button("Send to the site") {
                            let sent = values
                            values = [:]
                            reply(.signIn(option: option, values: sent))
                        }
                    }
                    Button("Don’t sign in", role: .destructive) {
                        values = [:]
                        reply(.cancelSignIn)
                    }
                }
                .onAppear { if option == nil { option = action.options?.first?.id } }
                .onDisappear { values = [:] }
            case .question:
                Text("The agent asks (untrusted)").font(.subheadline.weight(.semibold))
                Text(action.question ?? "")
                Text(
                    "Your answer is sent to the model and saved in OpenAI’s session. Never type a password here."
                )
                .font(.footnote).foregroundStyle(.secondary)
                TextField("Answer", text: $answer, axis: .vertical).textFieldStyle(.roundedBorder)
                HStack(spacing: 16) {
                    Button("Send") { reply(.answer(answer)) }
                        .disabled(answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    Button("Decline", role: .destructive) { reply(.decline) }
                }
            case .tool:
                let known = task.connections?.first { $0.name == action.server }
                Text("Allow this read from a connected server?").font(.subheadline.weight(.semibold))
                Text((known.map { $0.host + " · " + $0.label } ?? action.server ?? "Unknown server"))
                    .font(.footnote)
                Text(action.name ?? "Unnamed tool").font(.body.monospaced())
                    .accessibilityIdentifier("computer-tool")
                if let arguments = action.arguments {
                    Text("Sent with it (untrusted): " + arguments).font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                }
                if !task.permits(action) {
                    Text("This isn’t a read-only tool you allowed for this task, so it can only be denied.")
                        .font(.footnote)
                }
                HStack(spacing: 16) {
                    Button("Allow once") { reply(.tool(approve: true)) }.disabled(!task.permits(action))
                    Button("Deny", role: .destructive) { reply(.tool(approve: false)) }
                }
            case .function:
                Text("The agent asked for a tool Blot doesn’t offer").font(.subheadline.weight(.semibold))
                Text(action.name ?? "").font(.footnote.monospaced())
                Button("Decline", role: .destructive) { reply(.decline) }
            case .unsupported:
                Text("OpenAI is waiting for something Blot can’t answer").font(.subheadline.weight(.semibold))
                Text(action.name ?? "").font(.footnote.monospaced())
                Text("Stop the task, or handle it in your OpenAI API account.").font(.footnote)
            }
        }
        .buttonStyle(.bordered).disabled(busy)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.primary.opacity(0.4)))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("computer-request")
    }
}

struct ComputerSetupSheet: View {
    @ObservedObject var computers: ComputerCenter
    let setup: ComputerSetup
    @Environment(\.dismiss) private var dismiss
    @State private var includeTranscript = false
    @State private var sources = [ComputerConnection]()
    @State private var reading = Set<UUID>()

    var body: some View {
        if setup.isKeepGoing {
            keepGoingSheet
        } else {
            computerSheet
        }
    }

    private var keepGoingSheet: some View {
        NavigationStack {
            Form {
                if computers.testServer {
                    Section {
                        Label("Test server. Nothing here reaches OpenAI.", systemImage: "hammer")
                            .accessibilityIdentifier("computer-test-server")
                    }
                }
                Section("What is sent") {
                    Text(setup.prompt)
                    if setup.transcript != nil {
                        Picker("Include", selection: $includeTranscript) {
                            Text("Task text only").tag(false)
                            Text("Task and transcript so far").tag(true)
                        }
                        .accessibilityIdentifier("keep-going-transcript-picker")
                    } else {
                        Text("Only this task text is sent.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    LabeledContent("Recipient", value: "OpenAI")
                    LabeledContent(
                        "API project", value: computers.identity?.project ?? "Your API project")
                    if let org = computers.identity?.organization {
                        LabeledContent("Organization", value: org)
                    }
                    LabeledContent("Who pays", value: "Your API key, billed per use")
                    Text(computers.services.configuration.costNote).font(.footnote)
                    Text(
                        "Hosted runs are read-only. Any write or consequential action returns as Needs you for inline review. Retrieved content is untrusted. Ordinary chat stays on Sign in with ChatGPT."
                    ).font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Text("Who receives this and who pays")
                }
                Section {
                    Button("Continue") {
                        computers.start(setup, includeTranscript: includeTranscript)
                        dismiss()
                    }.accessibilityIdentifier("keep-going-continue")
                    Button("Not now", role: .cancel) {
                        computers.setup = nil
                        dismiss()
                    }.accessibilityIdentifier("keep-going-cancel")
                }
            }
            .navigationTitle("Keep going when I close Blot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") {
                        computers.setup = nil
                        dismiss()
                    }
                }
            }
        }
    }

    private var computerSheet: some View {
        NavigationStack {
            Form {
                if computers.testServer {
                    Section {
                        Label("Test server. Nothing here reaches OpenAI.", systemImage: "hammer")
                            .accessibilityIdentifier("computer-test-server")
                    }
                }
                Section("Request") { Text(setup.prompt) }
                Section {
                    Text(
                        "This runs a browser on a computer OpenAI hosts, through OpenAI’s Agents API. It is billed to your own OpenAI API account, separately from your ChatGPT plan. Blot has no server and pays for nothing. Chat keeps using your ChatGPT sign-in and never uses this key."
                    )
                    Text(
                        "Blot asks it only to read: no submitting, buying or posting. Once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t block an action there. Don’t allow sites where a stray click matters."
                    )
                    Text(computers.services.configuration.costNote)
                } header: {
                    Text("Who pays and what it can do")
                }.font(.footnote)
                if computers.connected {
                    Section("Connected API account") {
                        LabeledContent(
                            "Organization", value: computers.identity?.organization ?? "Not reported")
                        LabeledContent(
                            "Project", value: computers.identity?.project ?? "Not reported by OpenAI")
                        ComputerKeyRemoval(computers: computers, title: "Delete key from this iPhone")
                    }
                    if !sources.isEmpty {
                        Section {
                            ForEach(sources) { source in
                                let chosen = reading.contains(source.account)
                                Button {
                                    if chosen {
                                        reading.remove(source.account)
                                    } else {
                                        reading.insert(source.account)
                                    }
                                } label: {
                                    HStack {
                                        Text(source.host + " · " + source.label)
                                        Spacer()
                                        if chosen { Image(systemName: "checkmark").accessibilityHidden(true) }
                                    }
                                }
                                .accessibilityAddTraits(chosen ? .isSelected : [])
                            }
                        } header: {
                            Text("Let this task read from")
                        } footer: {
                            Text(
                                "Not used unless you choose it here. OpenAI connects with the sign-in in your vault and may call only that server’s read-only tools. What it reads goes to the model, and a page the task opens could try to make it repeat that elsewhere."
                            )
                        }.accessibilityIdentifier("computer-sources")
                    }
                    Section {
                        Button("Start on OpenAI’s computer") {
                            if reading.isEmpty {
                                computers.start(setup)
                                dismiss()
                            } else {
                                // The sheet closes itself once the task is saved.
                                let chosen = reading
                                Task { await computers.start(setup, reading: chosen) }
                            }
                        }.accessibilityIdentifier("computer-start")
                    }
                } else {
                    ComputerKeyEntry(computers: computers)
                }
            }
            .navigationTitle("Use a computer")
            .navigationBarTitleDisplayMode(.inline)
            .task(id: computers.connected) { sources = await computers.sources() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

struct ComputerKeyEntry: View {
    @ObservedObject var computers: ComputerCenter
    var onSaved: () -> Void = {}
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        Section {
            Link(
                "1. Create a key at platform.openai.com/api-keys",
                destination: URL(string: "https://platform.openai.com/api-keys")!)
            Text(
                "2. Choose Restricted and allow only api.agents.read, api.agents.write and api.responses.write."
            )
            Text(
                "3. Set a monthly hard spend limit on the key, and on its project under Limits, before you paste it."
            )
            Link(
                "Pro and Business plans may include API credits",
                destination: URL(
                    string: "https://developers.openai.com/api/docs/guides/chatgpt-api-credits")!)
        } header: {
            Text("Set up your own API key")
        }.font(.footnote)
        Section {
            SecureField("sk-…", text: $key).textInputAutocapitalization(.never)
                .autocorrectionDisabled().accessibilityIdentifier("computer-key")
            Button(computers.checking ? "Checking…" : "Check and save key") {
                let entered = key
                Task {
                    problem = await computers.connect(entered)
                    if problem == nil {
                        key = ""
                        onSaved()
                    }
                }
            }
            .disabled(key.isEmpty || computers.checking)
            .accessibilityIdentifier("computer-connect")
            if let problem { Text(problem).foregroundStyle(.secondary).font(.footnote) }
        } footer: {
            Text(
                "Blot checks the key with one free request, then keeps it in this iPhone’s Keychain only. It is never synced, logged, exported or shown to a model. Never paste a ChatGPT password or token."
            )
        }
    }
}

struct ComputerKeyRemoval: View {
    @ObservedObject var computers: ComputerCenter
    let title: String
    @State private var problem: String?
    @State private var confirmingDelete = false
    @State private var removing = false

    var body: some View {
        if confirmingDelete {
            let open = computers.openTasks.count
            Text(
                open == 0
                    ? "This disconnects Blot. Revoke the key at platform.openai.com to disable it everywhere."
                    : "Deleting the key does not stop work on OpenAI. Tasks left running keep costing money until they finish or you stop them in your API account."
            ).font(.footnote)
            if open > 0 {
                Button(
                    "Stop " + String(open) + " task(s), then delete key", role: .destructive
                ) {
                    remove(stopping: true)
                }.disabled(removing)
            }
            Button(open > 0 ? "Delete key only" : "Delete key", role: .destructive) {
                remove(stopping: false)
            }.disabled(removing).accessibilityIdentifier("computer-delete-confirm")
            Button("Keep key") { confirmingDelete = false }.disabled(removing)
        } else {
            Button(title, role: .destructive) {
                confirmingDelete = true
            }
        }
        if let problem { Text(problem).foregroundStyle(.secondary).font(.footnote) }
    }

    private func remove(stopping: Bool) {
        guard !removing else { return }
        removing = true
        Task {
            problem = await computers.disconnect(stopping: stopping)
            removing = false
            confirmingDelete = problem != nil
        }
    }
}

private struct ComputerSetupPresenter: ViewModifier {
    @ObservedObject var computers: ComputerCenter
    let router: Router

    func body(content: Content) -> some View {
        content.onChange(of: computers.setup, initial: true) { _, setup in
            router.dismiss { if case .computer(let shown) = $0 { shown != setup } else { false } }
            if let setup { router.present(.computer(setup)) }
        }
        .onChange(of: computers.scheduling, initial: true) { _, draft in
            router.dismiss { if case .computerSchedule(let shown) = $0 { shown != draft } else { false } }
            if let draft { router.present(.computerSchedule(draft)) }
        }
    }
}

extension View {
    @ViewBuilder func computerSetup(_ computers: ComputerCenter?, router: Router) -> some View {
        if let computers {
            modifier(ComputerSetupPresenter(computers: computers, router: router))
        } else {
            self
        }
    }
}

struct KeepGoingComposerButton: View {
    @ObservedObject var computers: ComputerCenter
    let action: () -> Void

    var body: some View {
        if computers.connected {
            Button("Keep going when I close Blot", systemImage: "icloud.and.arrow.up", action: action)
                .accessibilityIdentifier("keep-going-composer")
        }
    }
}

struct KeepGoingHandoffButton: View {
    @ObservedObject var computers: ComputerCenter
    let action: () -> Void

    var body: some View {
        if computers.connected {
            Button("Keep going when I close Blot", systemImage: "icloud.and.arrow.up", action: action)
                .font(.subheadline)
                .frame(minHeight: 44)
                .accessibilityIdentifier("keep-going-handoff")
        }
    }
}

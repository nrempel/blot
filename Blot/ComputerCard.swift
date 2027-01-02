import SwiftUI

extension View {
    func confirmDeletion(
        _ title: String, isPresented: Binding<Bool>, action: String, message: String,
        perform: @escaping () -> Void
    ) -> some View {
        self.confirmationDialog(title, isPresented: isPresented, titleVisibility: .visible) {
            Button(action, role: .destructive, action: perform)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(message)
        }
    }
}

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

    private var cost: String? {
        task.spent.map { "$" + String(format: "%.2f", Double($0) / 100) }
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
        task.testServer != true && task.taskKind == .keepGoing && task.state == .working
            && task.creation == .confirmed && task.session != nil && !stopping && task.stopRequested != true
    }

    private var statusTitle: String {
        if stopping && task.settled { return "Deleting…" }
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
                if !runningOnOpenAI {
                    Text(task.sourceLabel).font(.footnote).foregroundStyle(ReviewDetailStyle())
                        .accessibilityIdentifier("computer-source")
                }
                if let cost {
                    Text((task.testServer == true ? "Simulated cost: " : "About ") + cost)
                        .font(.footnote).accessibilityIdentifier("computer-cost")
                } else if task.session != nil || !task.actions.isEmpty {
                    Text(
                        task.testServer == true
                            ? "Simulated cost: not reported" : "Cost not reported by OpenAI"
                    )
                    .font(.footnote).accessibilityIdentifier("computer-cost")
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
            if !task.cited.isEmpty {
                Text("Sources").font(.caption).foregroundStyle(ReviewDetailStyle())
                ForEach(task.cited, id: \.self) { url in
                    Link(url.absoluteString, destination: url).font(.footnote)
                }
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
                    Text(task.answerLabel)
                        .font(.caption).foregroundStyle(ReviewDetailStyle())
                    ResultText(text: task.answer).accessibilityIdentifier("computer-answer")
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
        if task.session != nil || !task.approvedOrigins.isEmpty || !task.cited.isEmpty || !task.steps.isEmpty
            || !task.files.isEmpty || task.connections?.isEmpty == false
        {
            DisclosureGroup("Details") {
                VStack(alignment: .leading, spacing: 8) {
                    Text(task.sourceLabel).font(.footnote)
                    if !task.approvedOrigins.isEmpty || (task.testServer != true && !task.steps.isEmpty) {
                        Text(
                            "Blot asked it only to read. Check before acting on web content. Once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t confirm nothing was submitted, bought or posted there."
                        ).font(.footnote)
                    }
                    if task.testServer != true {
                        if let cost {
                            Text("OpenAI reports about " + cost + " spent.").font(.footnote)
                        } else {
                            Text(ComputerConfiguration.unreportedCost).font(.footnote)
                        }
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
                    if !task.steps.isEmpty {
                        Text(
                            task.testServer == true
                                ? "Simulated browser steps" : "Browser steps OpenAI reported"
                        ).font(.caption).foregroundStyle(.secondary)
                        if task.steps.count > 12 {
                            Text("Only the last 12 saved steps are listed.").font(.caption)
                        }
                        ForEach(task.steps.suffix(12)) { step in
                            Text(step.summary).font(.footnote)
                        }
                        screenshot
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

    @ViewBuilder private var screenshot: some View {
        if let index = task.steps.lastIndex(where: { $0.shot != nil }),
            let file = task.steps[index].shot, let url = folder.url(file, task: task.id),
            let image = UIImage(contentsOfFile: url.path)
        {
            let caption = task.steps[index].screenshotLabel(at: index, count: task.steps.count)
            Text(caption).font(.footnote).accessibilityHidden(true)
            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityLabel(caption)
        }
    }

    @ViewBuilder private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            if task.state == .paused || task.state == .working {
                Button("Check again") { run { await computers.check(task.id) } }
                    .accessibilityIdentifier("computer-check")
            }
            if !task.settled || (task.session != nil && task.remote != .deleted) {
                Button(task.settled ? "Delete from OpenAI" : "Stop", role: .destructive) {
                    confirmingStop = true
                }.accessibilityIdentifier("computer-stop")
                    .confirmDeletion(
                        task.settled
                            ? "Delete this task from OpenAI?" : "Stop this task and delete it from OpenAI?",
                        isPresented: $confirmingStop,
                        action: task.settled ? "Delete from OpenAI" : "Stop and delete",
                        message: "Blot keeps the result and any files it can save on this iPhone."
                    ) {
                        stopping = true
                        let id = task.id
                        Task {
                            await computers.stop(id)
                            stopping = false
                        }
                    }
            }
            if task.settled {
                Button("Remove card") { computers.remove(task.id) }
                if task.remote != .deleted && (task.session != nil || task.creation == .sent) {
                    Text(
                        "Removing the card also removes its saved files from this iPhone. It doesn’t delete the task from OpenAI."
                    )
                    .font(.footnote).foregroundStyle(ReviewDetailStyle())
                }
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
                    Text("Agent’s reason (untrusted): " + reason).font(.footnote)
                        .foregroundStyle(ReviewDetailStyle())
                }
                if !action.validOrigin {
                    Text("This isn’t a plain website address, so it can only be denied.").font(.footnote)
                }
                if action.validOrigin {
                    Text(
                        "Access lasts for this task. Read-only request, but Blot can’t block clicks that submit, buy or post."
                    )
                    .font(.footnote).foregroundStyle(ReviewDetailStyle())
                    DisclosureGroup("Details") {
                        Text(
                            "OpenAI doesn’t check each click with Blot. Don’t allow sites where a stray click matters."
                        )
                    }.font(.footnote)
                }
                VStack(alignment: .leading, spacing: 8) {
                    if action.validOrigin {
                        Button("Allow for this task") { reply(.origin(approve: true)) }
                            .accessibilityIdentifier("computer-allow-task")
                    }
                    Button("Deny") { reply(.origin(approve: false)) }
                        .accessibilityIdentifier("computer-deny")
                }
            case .signIn:
                Text("The site asks you to sign in").font(.subheadline.weight(.semibold))
                Text(action.origin ?? "Unknown site").font(.body.monospaced())
                if let reason = action.reason {
                    Text("Agent’s reason (untrusted): " + reason).font(.footnote).foregroundStyle(.secondary)
                }
                if familiar {
                    Text("Goes to OpenAI’s browser for this site only. Not saved by Blot.")
                        .font(.footnote).foregroundStyle(ReviewDetailStyle())
                    DisclosureGroup("Details") {
                        Text("OpenAI expires this request after five minutes.")
                    }.font(.footnote)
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
                Text("Stop the task, or handle it in your OpenAI account.").font(.footnote)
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
    @EnvironmentObject private var store: Store
    @ObservedObject var computers: ComputerCenter
    let setup: ComputerSetup
    @Environment(\.dismiss) private var dismiss
    @State private var includeTranscript = false
    @State private var sources = [ComputerConnection]()
    @State private var reading = Set<UUID>()
    @State private var settingUp = false
    @State private var edited: String?
    @FocusState private var writing: Bool

    private var request: ComputerSetup {
        var request = setup
        request.prompt = (edited ?? setup.prompt).trimmingCharacters(in: .whitespacesAndNewlines)
        return request
    }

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
                    Text(payer)
                    Text(capSummary)
                    if !computers.testServer { Text("OpenAI may not report the cost.") }
                    if let project = computers.identity?.project {
                        LabeledContent("Project", value: project)
                    }
                    if let org = computers.identity?.organization {
                        LabeledContent("Organization", value: org)
                    }
                    Text("Read-only. Writes need inline approval.")
                    DisclosureGroup("Details") {
                        Text(
                            "Retrieved content is untrusted. Consequential actions return to Needs you for review."
                        )
                        Text(ConsentProposal.twoAccounts)
                        Text(computers.services.configuration.costNote)
                    }.font(.footnote)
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
                Section("Request") {
                    TextField(
                        "What should it do?",
                        text: Binding(get: { edited ?? setup.prompt }, set: { edited = $0 }), axis: .vertical
                    )
                    .lineLimit(1...4).focused($writing).accessibilityIdentifier("computer-prompt")
                }
                if computers.connected {
                    Section {
                        Text(payer)
                        Text(capSummary)
                        if !computers.testServer { Text("OpenAI may not report the cost.") }
                        Text(browserBoundary)
                        details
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
                        }.accessibilityIdentifier("computer-sources")
                        Section {
                            Text(
                                "Only selected sources go to OpenAI. Websites may try to expose what it reads."
                            )
                            DisclosureGroup("Details") {
                                Text(
                                    "OpenAI uses the sign-in in your vault for read-only tools. Tool results go to the model."
                                )
                            }
                        }.font(.footnote)
                    }
                    Section {
                        ComputerPrimaryButton(title: "Start on OpenAI’s computer") {
                            let pending = request
                            if reading.isEmpty {
                                computers.start(pending)
                            } else {
                                let chosen = reading
                                Task { await computers.start(pending, reading: chosen) }
                            }
                        }.disabled(request.prompt.isEmpty).accessibilityIdentifier("computer-start")
                        if let issue = store.issue { Text(issue).font(.footnote) }
                        NavigationLink("Key and account") { account }
                            .accessibilityIdentifier("computer-account")
                    }
                } else {
                    Section {
                        Text(payer)
                        Text(capSummary)
                        Text(browserBoundary)
                        ComputerPrimaryButton(title: "Set up (3 steps)") { settingUp = true }
                            .accessibilityIdentifier("computer-setup")
                    } header: {
                        Text("Let Blot use a browser for this")
                    }
                    Section { details }
                }
            }
            .navigationTitle("Use a computer")
            .navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .onAppear { writing = request.prompt.isEmpty }
            .task(id: computers.connected) { sources = await computers.sources() }
            .onChange(of: computers.connected) {
                settingUp = false
            }
            .navigationDestination(isPresented: $settingUp) {
                Form { ComputerKeyEntry(computers: computers) }
                    .navigationTitle("Set up").navigationBarTitleDisplayMode(.inline)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
            }
        }
    }

    private var account: some View {
        Form {
            Section {
                LabeledContent(
                    "Organization", value: computers.identity?.organization ?? "Not reported")
                LabeledContent(
                    "Project", value: computers.identity?.project ?? "Not reported by OpenAI")
                Text("Key stored only in this iPhone’s Keychain.")
                DisclosureGroup("Details") {
                    Text("Blot never syncs, logs, exports or sends the key to a model.")
                }
            }
            Section {
                ComputerKeyRemoval(computers: computers, title: "Delete key from this iPhone")
            }
        }
        .navigationTitle("Key and account").navigationBarTitleDisplayMode(.inline)
    }

    private var cap: String { String(computers.services.configuration.spendLimit / 100) }
    private var payer: String {
        computers.testServer
            ? "Test server · No OpenAI billing" : "Your OpenAI API account pays, not your ChatGPT plan."
    }
    private var capSummary: String { "About $" + cap + " per task · Best-effort cap" }
    private var browserBoundary: String {
        computers.testServer
            ? "Simulated browser · No websites are opened"
            : "OpenAI gets a read-only request. On allowed sites, Blot can’t block clicks."
    }

    /// Everything the short lines above leave out, one tap away before the person commits.
    private var details: some View {
        DisclosureGroup("Details") {
            Group {
                Text("Blot sends OpenAI the request above with its own read-only instructions.")
                Text(
                    "OpenAI hosts the browser. Ordinary chat keeps using ChatGPT sign-in and never uses this key."
                )
                Text(
                    "Blot asks it only to read: no submitting, buying or posting. Once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t block an action there. Don’t allow sites where a stray click matters."
                )
                Text(computers.services.configuration.costNote)
            }.font(.footnote)
        }.accessibilityIdentifier("computer-details")
    }
}

private struct ComputerPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color(uiColor: .label))
        .foregroundStyle(Color(uiColor: .systemBackground))
    }
}

/// Step one of three. Each step is one page with one thing to do.
struct ComputerKeyEntry: View {
    @ObservedObject var computers: ComputerCenter
    var onSaved: () -> Void = {}
    @State private var copied = false

    static let permissions = "api.agents.read\napi.agents.write\napi.responses.write"

    var body: some View {
        Section {
            Text("Create a key at OpenAI").font(.headline)
            Text("Choose Restricted and enable only these permissions:")
            Text(Self.permissions).font(.footnote.monospaced())
            Link("Open OpenAI", destination: URL(string: "https://platform.openai.com/api-keys")!)
            Button(copied ? "Copied the three permissions" : "Copy the three permissions") {
                UIPasteboard.general.string = Self.permissions
                copied = true
            }.accessibilityIdentifier("computer-copy-permissions")
        } header: {
            Text("Step 1 of 3")
        } footer: {
            Link(
                "ChatGPT Pro or Business? Your plan may include monthly credits for this.",
                destination: URL(
                    string: "https://developers.openai.com/api/docs/guides/chatgpt-api-credits")!
            ).font(.footnote).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        Section {
            NavigationLink("Next: set a monthly limit") {
                Form {
                    Section("Step 2 of 3") {
                        Text("Set a monthly limit").font(.headline)
                        Text(
                            "Set a hard limit on both the key and its project."
                        )
                        DisclosureGroup("Details") {
                            Text("A budget alert alone won’t stop spending.")
                        }
                        Link(
                            "Open limits at OpenAI",
                            destination: URL(
                                string: "https://platform.openai.com/settings/organization/limits")!)
                    }
                    Section {
                        NavigationLink("Next: paste the key") {
                            Form { ComputerKeyPaste(computers: computers, onSaved: onSaved) }
                                .navigationTitle("Set up").navigationBarTitleDisplayMode(.inline)
                        }.accessibilityIdentifier("computer-next-paste")
                    }
                }
                .navigationTitle("Set up").navigationBarTitleDisplayMode(.inline)
            }.accessibilityIdentifier("computer-next-limit")
        }
    }
}

private struct ComputerKeyPaste: View {
    @ObservedObject var computers: ComputerCenter
    let onSaved: () -> Void
    @State private var key = ""
    @State private var problem: String?

    var body: some View {
        Section {
            Text("Paste the key").font(.headline)
            Text("This iPhone’s Keychain only. Never paste a ChatGPT password or token.")
                .font(.footnote)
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
            DisclosureGroup("Details") {
                Text(
                    "Blot checks the key once at no charge. It never syncs, logs, exports or sends the key to a model."
                )
            }.font(.footnote)
        } header: {
            Text("Step 3 of 3")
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
                    ? "This disconnects Blot but doesn’t cancel remote tasks. Revoke the key at platform.openai.com to disable it everywhere."
                    : "Deleting the key does not stop work on OpenAI. Tasks left running keep costing money until they finish or you stop them in your OpenAI account."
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

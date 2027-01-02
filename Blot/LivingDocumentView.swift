import SwiftUI

// Living documents are shown inside the channel: rows on the channel page and a
// pushed page for each document. No tab, sheet or alert is added.

/// The channel page rows. Draws nothing until the channel keeps a document.
struct LivingDocumentRows: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        let documents = store.channel.livingDocuments
        if !documents.isEmpty {
            Section("Living documents") {
                ForEach(documents) { document in
                    NavigationLink {
                        LivingDocumentPage(id: document.id)
                    } label: {
                        LivingDocumentLabel(document: document)
                    }
                    .accessibilityIdentifier("living-document-" + document.title)
                }
            }
            .task { store.settleDocuments() }
        }
    }
}

/// Title, one honest status line and a mark for an update not yet seen.
struct LivingDocumentLabel: View {
    @EnvironmentObject private var store: Store
    let document: LivingDocument

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { clock in
            let status = store.channel.documentStatus(document, now: clock.date)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.title).font(.inkTitle)
                    Text(status.line).font(.inkMeta).foregroundStyle(InkColor.secondary)
                }
                if document.unread {
                    Spacer()
                    Image(systemName: "circle.fill").font(.caption2).accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                document.title + ". " + status.line + (document.unread ? ". New update" : ""))
        }
    }
}

/// Beside an answer that is kept updated: one line that opens its document.
struct LivingDocumentLinks: View {
    @EnvironmentObject private var store: Store
    let turn: Turn

    var body: some View {
        ForEach(turn.workers) { worker in
            if let document = store.channel.document(from: worker.id) {
                NavigationLink {
                    LivingDocumentPage(id: document.id)
                } label: {
                    Label(
                        "Living document · v\(document.version) · " + document.policy.disclosure,
                        systemImage: "doc.text"
                    )
                    .font(.inkMeta).frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .accessibilityHint("Opens " + document.title)
                .accessibilityIdentifier("living-document-link")
            }
        }
    }
}

/// The answer menu action. Promoting copies only the answer's text and sources.
struct KeepUpdatedButton: View {
    @EnvironmentObject private var store: Store
    let route: WorkerRoute
    var title = "Keep this updated"

    var body: some View {
        if store.channel.document(from: route.worker) == nil {
            Button(title, systemImage: "arrow.triangle.2.circlepath") { store.keepUpdated(route) }
                .accessibilityIdentifier("keep-updated")
        }
    }
}

/// The on-open routine. It runs only while Blot is open, on the ChatGPT plan.
struct DocumentRoutine: ViewModifier {
    @EnvironmentObject private var store: Store
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .task(id: store.channel.id) { check() }
            .onChange(of: phase) { _, _ in check() }
            .onChange(of: store.canRequest) { _, _ in check() }
    }

    private func check() {
        guard phase == .active, store.canRequest, !store.tour else {
            store.settleDocuments()
            return
        }
        store.refreshDueDocuments()
    }
}

struct LivingDocumentPage: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var title = ""
    @State private var changes: DocumentDiff?
    @State private var opened = false

    var body: some View {
        if let document = store.channel.document(id) {
            List {
                status(document)
                if !document.held.isEmpty { held(document) }
                if let changes {
                    Section("What changed") { DocumentChanges(diff: changes) }
                }
                ForEach(document.sections) { section in
                    Section {
                        DocumentSectionText(section: section)
                        NavigationLink("Edit") {
                            DocumentSectionEditor(document: id, section: section)
                        }
                        .font(.inkMeta)
                        .accessibilityLabel("Edit " + section.title)
                    } header: {
                        Text(section.title)
                    } footer: {
                        if section.mine { Text("Edited by you. Updates won’t replace it without asking.") }
                    }
                }
                DocumentSources(sources: document.latest.sources)
                actions(document)
            }
            .navigationTitle(document.title)
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                title = document.title
                guard !opened else { return }
                opened = true
                changes = document.unseenDiff
                store.settleDocuments()
                store.changeDocument(id) { $0.markViewed() }
            }
            .onChange(of: document.version) { old, new in
                // An update that lands while the page is open is shown as a change, not swapped in silently.
                if document.latest.author == .agent, let diff = document.diff(for: new), !diff.isEmpty,
                    new == old + 1
                {
                    changes = diff
                }
                store.changeDocument(id) { $0.markViewed() }
            }
        } else {
            ContentUnavailableView("This document was removed", systemImage: "doc.text")
        }
    }

    private func status(_ document: LivingDocument) -> some View {
        Section {
            TimelineView(.periodic(from: .now, by: 60)) { clock in
                let snapshot = store.channel.documentStatus(document, now: clock.date)
                InkStatusRow(status: snapshot.status, fact: snapshot.fact)
            }
            if document.refresh != nil {
                Text("The update request is in this channel’s conversation.")
                    .font(.inkMeta).foregroundStyle(InkColor.secondary)
            } else {
                Button("Update now", systemImage: "arrow.clockwise") { store.refreshDocument(id) }
                    .disabled(!store.canRequest || store.tour)
                    .accessibilityIdentifier("update-document")
            }
        } footer: {
            Text(
                "Version \(document.version) · "
                    + document.updated.formatted(date: .abbreviated, time: .shortened)
                    + "\n" + document.policy.disclosure)
        }
    }

    private func held(_ document: LivingDocument) -> some View {
        Section {
            ForEach(document.held) { change in
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        change.kind == .replace
                            ? "Blot’s update for " + change.section.title
                            : "Blot added back " + change.section.title
                    )
                    .font(.inkStatus)
                    Text(change.section.body).font(.inkBody).textSelection(.enabled)
                }
                .accessibilityElement(children: .combine)
                Button(change.kind == .replace ? "Use Blot’s update" : "Add it back") {
                    store.changeDocument(id) { $0.resolve(change.id, accept: true, now: .now) }
                }
                Button(change.kind == .replace ? "Keep mine" : "Leave it out") {
                    store.changeDocument(id) { $0.resolve(change.id, accept: false, now: .now) }
                }
            }
        } header: {
            Text("Waiting for you")
        } footer: {
            Text("Your text is unchanged until you choose.")
        }
    }

    private func actions(_ document: LivingDocument) -> some View {
        Section {
            Picker(
                "Updates",
                selection: Binding(
                    get: { document.policy.cadence },
                    set: { value in store.changeDocument(id) { $0.policy.cadence = value } })
            ) {
                ForEach(DocumentRefreshPolicy.Cadence.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.navigationLink)
            TextField("Title", text: $title)
                .submitLabel(.done)
                .onSubmit {
                    store.changeDocument(id) { $0.rename(title) }
                    title = store.channel.document(id)?.title ?? title
                }
                .accessibilityLabel("Document title")
            NavigationLink("Add a section") { DocumentSectionEditor(document: id, section: nil) }
            NavigationLink("Earlier versions") { DocumentHistory(id: id) }
                .accessibilityIdentifier("document-history")
            ShareLink("Share as Markdown", item: document.markdown())
            Menu("Remove") {
                Button("Stop keeping this document", systemImage: "trash", role: .destructive) {
                    store.removeDocument(id)
                    dismiss()
                }
            }
            .foregroundStyle(InkColor.destructive)
        } footer: {
            Text(
                "Updates use your ChatGPT plan and run only while Blot is open. Removing the document keeps the original answer."
            )
        }
    }
}

struct DocumentSectionText: View {
    let section: DocumentSection

    var body: some View {
        // Plain text. Links in retrieved text open only from the checked list below it.
        Text(section.body).font(.inkBody).textSelection(.enabled)
        ForEach(section.citations, id: \.self) { DocumentCitationLink(citation: $0) }
    }
}

struct DocumentCitationLink: View {
    let citation: DocumentCitation

    var body: some View {
        Link(destination: citation.url) {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(citation.label)
                    if let host = citation.url.host, host != citation.label {
                        Text(host).foregroundStyle(InkColor.secondary)
                    }
                }
            } icon: {
                Image(systemName: "arrow.up.right").accessibilityHidden(true)
            }
            .font(.inkMeta)
        }
        .accessibilityLabel("Source: " + citation.label)
        .accessibilityHint("Opens " + (citation.url.host ?? "the link") + " in your browser")
    }
}

struct DocumentSources: View {
    let sources: [DocumentCitation]

    var body: some View {
        if !sources.isEmpty {
            Section("Sources") {
                ForEach(sources, id: \.self) { DocumentCitationLink(citation: $0) }
            }
        }
    }
}

/// What changed, in words: Added, Changed or Removed for each line, grouped by section.
struct DocumentChanges: View {
    let diff: DocumentDiff

    var body: some View {
        if diff.isEmpty {
            Text("No changes").font(.inkBody)
        }
        ForEach(diff.sections) { section in
            VStack(alignment: .leading, spacing: 6) {
                Text(section.kind.rawValue + " · " + section.title).font(.inkStatus)
                ForEach(section.lines) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.kind.rawValue).font(.inkMeta).foregroundStyle(InkColor.secondary)
                        if let earlier = line.earlier {
                            Text(earlier).font(.inkBody).strikethrough().foregroundStyle(InkColor.secondary)
                        }
                        Text(line.text).font(.inkBody)
                            .strikethrough(line.kind == .removed)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line.spoken)
                }
            }
            ForEach(section.citations, id: \.self) { DocumentCitationLink(citation: $0) }
        }
    }
}

struct DocumentHistory: View {
    @EnvironmentObject private var store: Store
    let id: UUID

    var body: some View {
        List {
            if let document = store.channel.document(id) {
                Section {
                    ForEach(document.newest) { revision in
                        NavigationLink {
                            DocumentRevisionPage(id: id, version: revision.version)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(
                                    "v\(revision.version) · "
                                        + revision.date.formatted(date: .abbreviated, time: .shortened)
                                )
                                .font(.inkStatus)
                                Text(
                                    revision.version == 1
                                        ? "Created"
                                        : revision.summary + " · "
                                            + (document.diff(for: revision.version)?.summary ?? "")
                                )
                                .font(.inkMeta).foregroundStyle(InkColor.secondary)
                            }
                        }
                    }
                } footer: {
                    Text(
                        "Restoring a version adds a new one. Blot keeps the first version and the newest 199."
                    )
                }
                if !document.receipts.isEmpty {
                    Section("Checks") {
                        ForEach(document.receipts.reversed()) { receipt in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(receipt.fact).font(.inkBody)
                                Text(receipt.date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.inkMeta).foregroundStyle(InkColor.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
        .navigationTitle("Earlier versions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DocumentRevisionPage: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    let version: Int

    var body: some View {
        List {
            if let document = store.channel.document(id), let revision = document.revision(version) {
                Section {
                    Text(
                        revision.summary + " · "
                            + revision.date.formatted(date: .abbreviated, time: .shortened)
                    )
                    .font(.inkStatus)
                    if revision.version != document.version {
                        Button("Restore as v\(document.version + 1)") {
                            store.changeDocument(id) { $0.restore(version, now: .now) }
                            dismiss()
                        }
                        .accessibilityIdentifier("restore-version")
                    }
                }
                if let diff = document.diff(for: version), version > 1 {
                    Section("What changed in this version") { DocumentChanges(diff: diff) }
                }
                ForEach(revision.sections) { section in
                    Section(section.title) { DocumentSectionText(section: section) }
                }
                DocumentSources(sources: revision.sources)
            }
        }
        .navigationTitle("Version \(version)")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The person's own edit. Saving makes a new version marked as theirs.
struct DocumentSectionEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    let document: UUID
    let section: DocumentSection?
    @State private var heading = ""
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        Form {
            Section("Heading") {
                TextField("Heading", text: $heading).accessibilityLabel("Section heading")
            }
            Section {
                TextEditor(text: $text).frame(minHeight: 200).accessibilityLabel("Section text")
            } header: {
                Text("Text")
            } footer: {
                Text(
                    problem
                        ?? "Blot keeps your wording. A later update for this section waits for your choice.")
            }
            if let section, (store.channel.document(document)?.sections.count ?? 0) > 1 {
                Section {
                    Menu("Remove section") {
                        Button("Remove " + section.title, systemImage: "trash", role: .destructive) {
                            store.changeDocument(document) { $0.remove(section.key, now: .now) }
                            dismiss()
                        }
                    }
                    .foregroundStyle(InkColor.destructive)
                }
            }
        }
        .navigationTitle(section == nil ? "Add a section" : "Edit section")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            guard heading.isEmpty, text.isEmpty else { return }
            heading = section?.heading ?? ""
            text = section?.body ?? ""
        }
    }

    private func save() {
        var saved = false
        store.changeDocument(document) {
            saved = $0.edit(section?.key, heading: heading, body: text, now: .now)
        }
        // An unchanged save is still a success.
        if saved {
            dismiss()
        } else {
            problem = "Couldn’t save. Use a heading that no other section has, and shorter text."
        }
    }
}

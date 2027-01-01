import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let entries = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = entries.flatMap { $0.attachments ?? [] }
        let view = SharePreview(providers: providers) { [weak self] saved in
            if saved {
                self?.extensionContext?.completeRequest(returningItems: nil)
            } else {
                self?.extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
            }
        }
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.frame = self.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

private struct SharePreview: View {
    let providers: [NSItemProvider]
    let finish: (Bool) -> Void
    @State private var original: SharedItem?
    @State private var excerpt: SharedItem?
    @State private var includeExcerpt = false
    @State private var selectedPassage = false
    @State private var question = ""
    private var item: SharedItem? { includeExcerpt ? excerpt : original }
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Text(problem)
                } else if let item {
                    Section {
                        TextField("What should Blot do? (optional)", text: $question, axis: .vertical)
                            .lineLimit(2...6).privacySensitive().accessibilityIdentifier("share-question")
                        if item.asking(question) == nil {
                            Text("Shorten your question to 4 KB or less.").font(.footnote)
                        }
                    } footer: {
                        Text("You can edit this draft in Blot before sending.")
                    }
                    if excerpt != nil {
                        Section {
                            Toggle(
                                selectedPassage ? "Include selected passage" : "Include article excerpt",
                                isOn: $includeExcerpt)
                        } footer: {
                            Text(
                                includeExcerpt
                                    ? "Review the excerpt for private details. The address omits everything after ? or #."
                                    : "The page text will stay out of your draft.")
                        }
                    }
                    Section {
                        Text(verbatim: item.text).privacySensitive()
                    } footer: {
                        Text(
                            "Save on this iPhone for the last workspace you opened. Open Blot within seven days to choose a channel. Nothing is sent or fetched."
                        )
                    }
                } else {
                    ProgressView("Reading selection…")
                }
            }
            .navigationTitle("Save to Blot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { finish(false) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let item = item?.asking(question), let inbox = ShareInbox.shared else { return }
                        do {
                            try inbox.save(item)
                            finish(true)
                        } catch ShareInbox.Failure.occupied {
                            problem = "Open Blot to review your previous share first."
                        } catch {
                            problem = "Couldn’t save this selection. Open Blot and try again."
                        }
                    }.disabled(item?.asking(question) == nil || problem != nil)
                }
            }
        }.task {
            guard let inbox = ShareInbox.shared else {
                problem = "Not available in this build. Sharing requires access to Blot’s App Group."
                return
            }
            guard let workspace = inbox.active else {
                problem = "Open Blot on this iPhone before sharing."
                return
            }
            do {
                let lists = providers.filter {
                    $0.hasItemConformingToTypeIdentifier(UTType.propertyList.identifier)
                }
                guard providers.count == 1 || (providers.count == 2 && lists.count == 1) else {
                    throw ShareInbox.Failure.invalid
                }
                if let list = lists.first,
                    let value = try? await list.loadItem(
                        forTypeIdentifier: UTType.propertyList.identifier, options: nil),
                    let dictionary = value as? [String: Any],
                    let page = dictionary[NSExtensionJavaScriptPreprocessingResultsKey] as? [String: String],
                    let address = page["address"]
                {
                    let link = SharedItem(
                        id: UUID(), workspace: workspace, created: .now, kind: .link, text: address)
                    guard link.valid else { throw ShareInbox.Failure.invalid }
                    if let other = providers.first(where: { $0 !== list }) {
                        guard other.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                            let url = try await other.loadItem(
                                forTypeIdentifier: UTType.url.identifier, options: nil) as? URL,
                            url.absoluteString == address
                        else { throw ShareInbox.Failure.invalid }
                    }
                    selectedPassage = page["selection"] != nil
                    excerpt = (page["selection"] ?? page["excerpt"]).flatMap { link.includingExcerpt($0) }
                    original = link
                    return
                }
                guard providers.count == 1, let provider = providers.first else {
                    throw ShareInbox.Failure.invalid
                }
                let link = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
                let type = link ? UTType.url : .plainText
                guard provider.hasItemConformingToTypeIdentifier(type.identifier) else {
                    throw ShareInbox.Failure.invalid
                }
                let value = try await provider.loadItem(forTypeIdentifier: type.identifier, options: nil)
                let text: String?
                if link, let url = value as? URL {
                    text = url.absoluteString
                } else if let data = value as? Data, data.count <= 32768 {
                    text = String(data: data, encoding: .utf8)
                } else {
                    text = value as? String
                }
                let selection = SharedItem(
                    id: UUID(), workspace: workspace, created: .now, kind: link ? .link : .text,
                    text: text ?? "")
                guard selection.valid else { throw ShareInbox.Failure.invalid }
                original = selection
            } catch {
                problem = "Choose one HTTPS link or up to 32 KB of plain text."
            }
        }
    }
}

import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let entries = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let providers = entries.flatMap { $0.attachments ?? [] }
        let view = SharePreview(provider: providers.count == 1 ? providers.first : nil) { [weak self] saved in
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
    let provider: NSItemProvider?
    let finish: (Bool) -> Void
    @State private var item: SharedItem?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if let problem {
                    Text(problem)
                } else if let item {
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
                        guard let item, let inbox = ShareInbox.shared else { return }
                        do {
                            try inbox.save(item)
                            finish(true)
                        } catch ShareInbox.Failure.occupied {
                            problem = "Open Blot to review your previous share first."
                        } catch {
                            problem = "Couldn’t save this selection. Open Blot and try again."
                        }
                    }.disabled(item == nil || problem != nil)
                }
            }
        }.task {
            guard let workspace = ShareInbox.shared?.active else {
                problem = "Open Blot on this iPhone before sharing."
                return
            }
            do {
                guard let provider else { throw ShareInbox.Failure.invalid }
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
                item = selection
            } catch {
                problem = "Choose one HTTPS link or up to 32 KB of plain text."
            }
        }
    }
}

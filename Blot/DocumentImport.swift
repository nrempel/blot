import Foundation

struct PDFSelection {
    let pages: [Int]

    init(_ selection: String, count: Int) throws {
        let invalid = Problem("Choose pages from 1 to \(count), like 1, 3–5.")
        guard selection.utf8.count <= 256 else { throw invalid }
        var selected = Set<Int>()
        let parts = selection.replacingOccurrences(of: "–", with: "-")
            .split(separator: ",", omittingEmptySubsequences: false)
        for part in parts {
            let ends = part.split(separator: "-", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard ends.count <= 2, ends.allSatisfy({ $0.allSatisfy(\.isNumber) }),
                let start = ends.first.flatMap(Int.init), start > 0,
                let end = ends.last.flatMap(Int.init), start <= end, end <= count
            else { throw invalid }
            guard end - start < 20 else { throw Problem("Choose up to 20 pages at once.") }
            selected.formUnion(start...end)
            guard selected.count <= 20 else { throw Problem("Choose up to 20 pages at once.") }
        }
        pages = selected.sorted()
    }

    func extract(_ read: (Int) -> String?) throws -> Passage {
        var body = ""
        for number in pages {
            try Task.checkCancellation()
            guard let text = read(number)?.trimmingCharacters(in: .whitespacesAndNewlines),
                !text.isEmpty, !text.contains("\0")
            else { throw Problem("Page \(number) has no usable text. Leave it out or choose another PDF.") }
            let heading = (body.isEmpty ? "" : "\n\n") + "PDF page \(number)\n"
            guard text.utf8.count <= Passage.limit - body.utf8.count - heading.utf8.count else {
                throw Problem("The selected text exceeds 32 KB. Choose fewer pages.")
            }
            body += heading + text
        }
        let name = pages.count == 1 ? "PDF · Page \(pages[0])" : "PDF · \(pages.count) pages"
        var file = try Passage(name: name, bytes: Data(body.utf8))
        file.pdfPages = pages
        return file
    }
}

#if canImport(PDFKit)
    import PDFKit

    actor PDFReader {
        private var document: PDFDocument?

        func open(_ url: URL) throws -> Int {
            document = nil
            let data = try Passage.readBytes(
                url, limit: 20 * 1024 * 1024, tooLarge: "Choose a PDF up to 20 MB.")
            try Task.checkCancellation()
            guard let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.allowsCopying, pdf.pageCount > 0
            else {
                throw Problem("Choose an unlocked PDF that allows text copying.")
            }
            document = pdf
            return pdf.pageCount
        }

        func preview(_ range: String) throws -> Passage {
            guard let document else { throw Problem("Choose the PDF again.") }
            return try PDFSelection(range, count: document.pageCount).extract { number in
                document.page(at: number - 1)?.string
            }
        }
    }
#endif

#if os(iOS)
    import SwiftUI

    struct DocumentChoice: Identifiable {
        let id: UUID
        let url: URL
        let channel: UUID
        let owner: UUID?
    }

    struct DocumentImport: View {
        let choice: DocumentChoice
        @EnvironmentObject private var store: Store
        @Environment(\.dismiss) private var dismiss
        @State private var reader = PDFReader()
        @State private var count = 0
        @State private var range = "1"
        @State private var preview: Passage?
        @State private var issue: String?
        @FocusState private var editing: Bool

        private var destinationMatches: Bool {
            choice.channel == store.channel.id && choice.owner == store.state.owner
                && store.historyAvailable && !store.identityMismatch
        }

        var body: some View {
            NavigationStack {
                List {
                    if !destinationMatches {
                        Text("The destination changed. Choose this PDF again in the original channel.")
                    } else {
                        if count > 1 {
                            Section {
                                HStack {
                                    TextField(
                                        "1, 3–5",
                                        text: Binding(
                                            get: { range },
                                            set: { value in
                                                guard value != range else { return }
                                                range = value
                                                preview = nil
                                                issue = nil
                                            })
                                    )
                                    .focused($editing)
                                    .keyboardType(.numbersAndPunctuation)
                                    .accessibilityLabel("Pages to attach")
                                    .onSubmit { editing = false }
                                    Stepper(
                                        "Page",
                                        value: Binding(
                                            get: { min(count, max(1, Int(range) ?? 1)) },
                                            set: {
                                                range = String($0)
                                                preview = nil
                                                issue = nil
                                                editing = false
                                            }), in: 1...count
                                    )
                                    .labelsHidden()
                                    .disabled(Int(range).map { !(1...count).contains($0) } ?? true)
                                }
                            } header: {
                                Text("Pages · \(count) total")
                            } footer: {
                                Text("Choose a page or a range like 1, 3–5.")
                            }
                        }
                        if let issue {
                            Text(issue).foregroundStyle(.secondary)
                        } else if let preview {
                            Section {
                                AttachmentContent(file: preview)
                            } header: {
                                Text("Text for " + store.channel.name)
                            }
                        } else if !range.isEmpty {
                            ProgressView(count == 0 ? "Opening PDF…" : "Reading pages…")
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle("PDF preview")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Attach") {
                            guard let preview, destinationMatches else { return }
                            Task {
                                guard destinationMatches else { return }
                                if await store.attachFile(choice.id, read: { preview }) {
                                    dismiss()
                                } else {
                                    issue = "The draft changed. Choose this PDF again."
                                    self.preview = nil
                                }
                            }
                        }.disabled(preview == nil || !destinationMatches)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if preview != nil && destinationMatches {
                        Text("When you send, OpenAI receives the selected text and page numbers.")
                            .font(.footnote).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity).padding().background(.bar)
                    }
                }
                .task {
                    do {
                        count = try await reader.open(choice.url)
                    } catch {
                        issue =
                            (error as? Problem)?.message
                            ?? "Couldn’t open this PDF. Choose it again in Files."
                    }
                }
                .task(id: range + "/\(count)") {
                    guard count > 0, !range.isEmpty else { return }
                    let requested = range
                    do {
                        if editing { try await Task.sleep(for: .milliseconds(250)) }
                        let result = try await reader.preview(requested)
                        guard requested == range else { return }
                        try Task.checkCancellation()
                        preview = result
                    } catch {
                        if !Task.isCancelled && requested == range { issue = error.localizedDescription }
                    }
                }
                .onDisappear { store.cancelFileSelection(choice.id) }
            }
        }
    }
#endif

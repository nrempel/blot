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

struct PhotoText {
    static func review(_ lines: [String]) throws -> String {
        let text = lines.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .joined(separator: "\n")
        guard !text.isEmpty, !text.contains("\0") else {
            throw Problem("No readable text found. Try a clearer photo.")
        }
        guard text.utf8.count <= Passage.limit else {
            throw Problem("Too much text. Crop the photo to the part you need.")
        }
        return text
    }

    static func attachment(_ reviewed: String) throws -> Passage {
        var file = try Passage(name: "Text from photo", bytes: Data(reviewed.utf8))
        file.photoText = true
        return file
    }
}

enum ScanText {
    static func attachment(count: Int, read: (Int) async throws -> String) async throws -> Passage {
        guard (1...20).contains(count) else { throw Problem("Scan 1 to 20 pages at once.") }
        var body = ""
        for page in 1...count {
            try Task.checkCancellation()
            let text = try PhotoText.review([try await read(page)])
            let section = (body.isEmpty ? "" : "\n\n") + "Page \(page)\n" + text
            guard section.utf8.count <= Passage.limit - body.utf8.count else {
                throw Problem("The scanned text exceeds 32 KB. Scan fewer pages.")
            }
            body += section
        }
        var file = try Passage(name: "Scanned document", bytes: Data(body.utf8))
        file.photoText = true
        return file
    }
}

struct CameraImage: Codable, Equatable, Sendable {
    static let maxPixelSize = 1568
    static let maxBytes = 1_048_576

    let jpeg: Data
    let width: Int
    let height: Int

    var dataURL: String {
        "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }

    init(jpeg: Data, width: Int, height: Int) throws {
        guard width > 0, height > 0, width <= Self.maxPixelSize, height <= Self.maxPixelSize else {
            throw Problem("Couldn’t prepare this photo. Try another photo.")
        }
        let cleaned = try Self.stripMetadata(jpeg)
        guard !cleaned.isEmpty, cleaned.count <= Self.maxBytes else {
            throw Problem("This photo is too large to attach. Try another photo.")
        }
        self.jpeg = cleaned
        self.width = width
        self.height = height
    }

    /// Removes APP1..APP15 (EXIF, GPS, XMP, IPTC) and COM metadata segments from a JPEG.
    static func stripMetadata(_ data: Data) throws -> Data {
        let invalid = Problem("Couldn’t prepare this photo. Try another photo.")
        let bytes = [UInt8](data)
        guard bytes.count >= 4, bytes[0] == 0xFF, bytes[1] == 0xD8 else { throw invalid }
        var output = Data([0xFF, 0xD8])
        var index = 2
        var sawScan = false
        var sawEnd = false
        while index < bytes.count {
            guard bytes[index] == 0xFF else { throw invalid }
            while index < bytes.count && bytes[index] == 0xFF { index += 1 }
            guard index < bytes.count else { throw invalid }
            let marker = bytes[index]
            index += 1
            if marker == 0xD9 {
                output.append(contentsOf: [0xFF, 0xD9])
                sawEnd = true
                break
            }
            if marker == 0x01 || (0xD0...0xD7).contains(marker) {
                output.append(contentsOf: [0xFF, marker])
                continue
            }
            guard index + 2 <= bytes.count else { throw invalid }
            let length = (Int(bytes[index]) << 8) | Int(bytes[index + 1])
            guard length >= 2, index + length <= bytes.count else { throw invalid }
            let segmentEnd = index + length
            if marker == 0xDA {
                sawScan = true
                output.append(contentsOf: [0xFF, marker])
                output.append(contentsOf: bytes[index..<segmentEnd])
                index = segmentEnd
                let scanStart = index
                while index < bytes.count {
                    if bytes[index] == 0xFF {
                        guard index + 1 < bytes.count else { throw invalid }
                        let next = bytes[index + 1]
                        if next == 0x00 || (0xD0...0xD7).contains(next) {
                            index += 2
                            continue
                        }
                        if next == 0xFF {
                            index += 1
                            continue
                        }
                        break
                    }
                    index += 1
                }
                output.append(contentsOf: bytes[scanStart..<index])
                continue
            }
            let dropMetadata = (0xE1...0xEF).contains(marker) || marker == 0xFE
            if !dropMetadata {
                output.append(contentsOf: [0xFF, marker])
                output.append(contentsOf: bytes[index..<segmentEnd])
            }
            index = segmentEnd
        }
        guard sawScan, sawEnd else { throw invalid }
        return output
    }
}

#if canImport(ImageIO)
    import ImageIO

    extension CameraImage {
        static func prepare(_ rawBytes: Data) throws -> CameraImage {
            try Task.checkCancellation()
            guard !rawBytes.isEmpty, rawBytes.count <= 20 * 1024 * 1024 else {
                throw Problem("Choose a photo up to 20 MB.")
            }
            guard let source = CGImageSourceCreateWithData(rawBytes as CFData, nil) else {
                throw Problem("Couldn’t prepare this photo. Try another photo.")
            }
            for maxPixels in [Self.maxPixelSize, 1024] {
                try Task.checkCancellation()
                let options: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                ]
                guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
                else {
                    throw Problem("Couldn’t prepare this photo. Try another photo.")
                }
                for quality in [0.8, 0.65, 0.5, 0.35] {
                    try Task.checkCancellation()
                    let encoded = NSMutableData()
                    guard
                        let destination = CGImageDestinationCreateWithData(
                            encoded, "public.jpeg" as CFString, 1, nil)
                    else {
                        throw Problem("Couldn’t prepare this photo. Try another photo.")
                    }
                    let properties: [CFString: Any] = [
                        kCGImageDestinationLossyCompressionQuality: quality
                    ]
                    CGImageDestinationAddImage(destination, image, properties as CFDictionary)
                    guard CGImageDestinationFinalize(destination) else {
                        throw Problem("Couldn’t prepare this photo. Try another photo.")
                    }
                    if let prepared = try? CameraImage(
                        jpeg: encoded as Data, width: image.width, height: image.height)
                    {
                        return prepared
                    }
                }
            }
            throw Problem("This photo is too large to attach. Try another photo.")
        }
    }
#endif

#if canImport(Vision)
    import Vision

    @available(macOS 15.0, *)
    extension PhotoText {
        static func recognize(_ bytes: Data) async throws -> String {
            try Task.checkCancellation()
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 3072,
            ]
            guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            else { throw Problem("Couldn’t open this photo. Try a screenshot.") }
            var request = RecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.automaticallyDetectsLanguage = true
            let observations = try await request.perform(on: image)
            try Task.checkCancellation()
            return try review(observations.compactMap { $0.topCandidates(1).first?.string })
        }
    }
#endif

#if os(iOS)
    import SwiftUI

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

#if os(iOS)
    import AVFoundation
    import CoreTransferable
    import PhotosUI
    import UIKit
    import VisionKit

    enum CameraAccess {
        @MainActor static func request() async -> String? {
            guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
                return "Camera isn’t available on this device."
            }
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                return nil
            case .notDetermined:
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                return granted
                    ? nil : "Camera access is off. Allow Camera for Blot in Settings to take a photo."
            case .denied, .restricted:
                return "Camera access is off. Allow Camera for Blot in Settings to take a photo."
            @unknown default:
                return "Camera access is off. Allow Camera for Blot in Settings to take a photo."
            }
        }
    }

    extension CameraImage {
        static func passage(from rawBytes: Data) async throws -> Passage {
            let image = try await Task.detached(priority: .userInitiated) {
                try CameraImage.prepare(rawBytes)
            }.value
            try Task.checkCancellation()
            let recognized = (try? await PhotoText.recognize(image.jpeg)) ?? ""
            try Task.checkCancellation()
            return try Passage(camera: image, recognizedText: recognized)
        }
    }

    extension Conversation {
        var cameraCover: some View {
            Group {
                if scansDocument {
                    ScanCapture { result in
                        finishCapture(
                            result.map { scan in
                                { try await ScanCapture.passage(from: scan.get()) }
                            })
                    }
                } else {
                    CameraCapture { bytes in
                        finishCapture(
                            bytes.map { photo in
                                { try await CameraImage.passage(from: photo) }
                            })
                    }
                }
            }
            .ignoresSafeArea()
            .onDisappear {
                if let id = selectionID {
                    selectionID = nil
                    store.cancelFileSelection(id)
                }
            }
        }

        private func finishCapture(_ read: (() async throws -> Passage)?) {
            router.camera = false
            guard let id = selectionID else { return }
            selectionID = nil
            guard let read else {
                store.cancelFileSelection(id)
                return
            }
            Task {
                if await store.attachFile(id, read: read), channel.passage != nil {
                    router.present(.attachment)
                }
            }
        }
    }

    struct ScanCapture: UIViewControllerRepresentable {
        let finish: @MainActor (Result<VNDocumentCameraScan, Error>?) -> Void

        static var isSupported: Bool { VNDocumentCameraViewController.isSupported }

        static func passage(from scan: VNDocumentCameraScan) async throws -> Passage {
            try await ScanText.attachment(count: scan.pageCount) { page in
                guard let image = scan.imageOfPage(at: page - 1).jpegData(compressionQuality: 0.9) else {
                    throw Problem("Couldn’t open scanned page \(page).")
                }
                return try await PhotoText.recognize(image)
            }
        }

        func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

        func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
            let scanner = VNDocumentCameraViewController()
            scanner.delegate = context.coordinator
            return scanner
        }

        func updateUIViewController(_ controller: VNDocumentCameraViewController, context: Context) {}

        @MainActor final class Coordinator: NSObject, @preconcurrency VNDocumentCameraViewControllerDelegate {
            var finish: (@MainActor (Result<VNDocumentCameraScan, Error>?) -> Void)?

            init(finish: @escaping @MainActor (Result<VNDocumentCameraScan, Error>?) -> Void) {
                self.finish = finish
            }

            private func complete(_ result: Result<VNDocumentCameraScan, Error>?) {
                let callback = finish
                finish = nil
                callback?(result)
            }

            func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
                complete(nil)
            }

            func documentCameraViewController(
                _ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan
            ) {
                complete(.success(scan))
            }

            func documentCameraViewController(
                _ controller: VNDocumentCameraViewController, didFailWithError error: any Error
            ) {
                complete(.failure(Problem("Couldn’t scan the document. Try again.")))
            }
        }
    }

    struct CameraCapture: UIViewControllerRepresentable {
        let finish: @MainActor (Data?) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

        func makeUIViewController(context: Context) -> UIImagePickerController {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.cameraCaptureMode = .photo
            picker.delegate = context.coordinator
            return picker
        }

        func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

        @MainActor
        final class Coordinator: NSObject, UINavigationControllerDelegate,
            UIImagePickerControllerDelegate
        {
            var finish: (@MainActor (Data?) -> Void)?
            init(finish: @escaping @MainActor (Data?) -> Void) { self.finish = finish }

            private func complete(_ bytes: Data?) {
                guard let callback = finish else { return }
                finish = nil
                callback(bytes)
            }

            func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
                complete(nil)
            }

            func imagePickerController(
                _ picker: UIImagePickerController,
                didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
            ) {
                let image = info[.originalImage] as? UIImage
                complete(image?.jpegData(compressionQuality: 0.95))
            }
        }
    }

    private struct SelectedPhoto: Transferable {
        let bytes: Data
        static var transferRepresentation: some TransferRepresentation {
            FileRepresentation(importedContentType: .image) { received in
                let bytes = try Passage.readBytes(
                    received.file, limit: 20 * 1024 * 1024, tooLarge: "Choose a photo up to 20 MB.")
                return SelectedPhoto(bytes: bytes)
            }
        }
    }

    struct PhotoReview: View {
        let choice: PhotoChoice
        /// Shows the attached picture once this sheet closes.
        let attached: () -> Void
        @EnvironmentObject private var store: Store
        @Environment(\.dismiss) private var dismiss
        @State private var photo: PhotosPickerItem?
        @State private var text = ""
        @State private var issue: String?
        @State private var reading = false
        @State private var picking = true

        private var current: Bool {
            choice.channel == store.channel.id && choice.owner == store.state.owner
                && store.historyAvailable && !store.identityMismatch
        }

        var body: some View {
            NavigationStack {
                Group {
                    if !current {
                        ContentUnavailableView(
                            "Channel changed", systemImage: "text.viewfinder",
                            description: Text("Choose the photo again in the original channel."))
                    } else if reading {
                        ProgressView(choice.image ? "Preparing photo…" : "Reading text…")
                    } else if let issue {
                        ContentUnavailableView {
                            Label(
                                choice.image ? "Couldn’t attach photo" : "Couldn’t read photo",
                                systemImage: choice.image ? "photo" : "text.viewfinder")
                        } description: {
                            Text(issue)
                        } actions: {
                            Button("Choose another photo") {
                                photo = nil
                                picking = true
                            }
                        }
                    } else if photo != nil, !choice.image {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Check names and numbers. Delete anything private.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            TextEditor(text: $text)
                                .autocorrectionDisabled()
                                .accessibilityLabel("Recognized text")
                            Text(
                                text.utf8.count > Passage.limit
                                    ? "Shorten the text to 32 KB."
                                    : "Attach to " + store.channel.name
                                        + ". When you send, OpenAI receives this text only. The photo stays out of the conversation."
                            )
                            .font(.footnote).foregroundStyle(.secondary)
                        }.padding()
                    } else {
                        Button("Choose a photo") { picking = true }
                    }
                }
                .navigationTitle(choice.image ? "Photo library" : "Text from photo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    if !choice.image {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Attach") {
                                guard current, let file = try? PhotoText.attachment(text) else { return }
                                Task {
                                    guard current else { return }
                                    if let id = store.beginFileSelection(),
                                        await store.attachFile(id, read: { file })
                                    {
                                        dismiss()
                                    } else {
                                        dismiss()
                                        store.issue = "The draft changed. Choose the photo again."
                                    }
                                }
                            }.disabled(
                                !current || reading || issue != nil
                                    || (try? PhotoText.attachment(text)) == nil)
                        }
                    }
                }
                .photosPicker(isPresented: $picking, selection: $photo, matching: .images)
                .task(id: photo) {
                    guard let photo, current else { return }
                    reading = true
                    issue = nil
                    text = ""
                    defer { if !Task.isCancelled { reading = false } }
                    do {
                        guard let input = try await photo.loadTransferable(type: SelectedPhoto.self)
                        else { throw Problem("Choose a photo up to 20 MB.") }
                        if choice.image {
                            let picture = try await CameraImage.passage(from: input.bytes)
                            try Task.checkCancellation()
                            guard current, let id = store.beginFileSelection(),
                                await store.attachFile(id, read: { picture })
                            else { throw Problem("The draft changed. Choose the photo again.") }
                            attached()
                            return dismiss()
                        }
                        let result = try await PhotoText.recognize(input.bytes)
                        if current && !Task.isCancelled { text = result }
                    } catch {
                        if !Task.isCancelled {
                            issue = (error as? Problem)?.message ?? "Try a clearer photo up to 20 MB."
                        }
                    }
                }
            }
        }
    }
#endif

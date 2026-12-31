import Foundation

func checkDocuments() async throws {
    for input in [
        "", " ", ",", "1,", "1,,3", "-3", "0", "2-1", "1-2-3", "1a", "+1", "2—3", "7", "1,7", "1…3", "1-",
    ] {
        rejects { _ = try PDFSelection(input, count: 6) }
    }
    rejects { _ = try PDFSelection("1-21", count: 21) }
    rejects { _ = try PDFSelection("1-20,22", count: 22) }
    let selection = try PDFSelection("4, 1, 3 – 4", count: 5)
    assert(selection.pages == [1, 3, 4])
    var requested = [Int]()
    let file = try selection.extract {
        requested.append($0)
        return "Selected \($0)"
    }
    assert(requested == [1, 3, 4])
    assert(file.text == "PDF page 1\nSelected 1\n\nPDF page 3\nSelected 3\n\nPDF page 4\nSelected 4")
    for missing in [nil, "", " ", "\0"] as [String?] {
        rejects { _ = try selection.extract { $0 == 3 ? missing : "Good" } }
    }
    let first = try PDFSelection("1", count: 1)
    let maximum = String(repeating: "a", count: Passage.limit - "PDF page 1\n".utf8.count)
    let boundary = try first.extract { _ in maximum }
    assert(boundary.text.utf8.count == Passage.limit)
    rejects { _ = try first.extract { _ in maximum + "b" } }
    rejects { _ = try selection.extract { _ in String(repeating: "é", count: 6000) } }
    var channel = Channel(name: "Reading", draft: "Compare", passage: file)
    let worker = channel.submit()!
    let content = channel.context(for: worker).last!["content"]!
    assert(content.contains("untrusted") && content.contains(file.text))
    let restored = try JSONDecoder().decode(Channel.self, from: JSONEncoder().encode(channel))
    assert(restored.workers[0].passage == file && file.pdfPages == selection.pages)
    print("PDF page selection, exact text, missing pages, byte limits, request and archive passed")
    #if canImport(PDFKit) && os(macOS)
        try await checkPDFKit()
    #endif
}

#if canImport(PDFKit) && os(macOS)
    import CoreGraphics
    import CoreText

    private func checkPDFKit() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 300, height: 300)
        let context = CGContext(url as CFURL, mediaBox: &box, nil)!
        for line in ["First", "Private", "Third", ""] {
            context.beginPDFPage(nil)
            context.textPosition = CGPoint(x: 25, y: 100)
            let key = NSAttributedString.Key(kCTFontAttributeName as String)
            let text = NSAttributedString(
                string: line, attributes: [key: CTFontCreateWithName("Helvetica" as CFString, 14, nil)])
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
            context.endPDFPage()
        }
        context.closePDF()
        let reader = PDFReader()
        let count = try await reader.open(url)
        assert(count == 4)
        let file = try await reader.preview("1,3")
        assert(file.text.contains("First") && file.text.contains("Third") && !file.text.contains("Private"))
        do {
            _ = try await reader.preview("1,4")
            fatalError("Accepted a blank PDF page")
        } catch is Problem {}
        print("PDFKit extracted only the reviewed pages from a generated PDF")
    }
#endif

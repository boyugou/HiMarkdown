import MarkdownExport
import PDFKit
import XCTest
#if os(macOS)
@testable import HiMarkdown
#else
@testable import HiMarkdowniOS
#endif

/// The finished PDF file, as another app reads it. The Mac app and the iPhone and
/// iPad app print with different parts of the system, and both run these tests.
@MainActor
final class PDFPagesTests: XCTestCase {
    private let filler = "The tide pools fill twice a day and every survey point is counted at low water. "

    func testPaperAndMargins() async throws {
        let source = String(repeating: String(repeating: filler, count: 12) + "\n\n", count: 8)
        let choices = PDFPageSetup.Paper.allCases.map { ($0, PDFPageSetup.Margins.normal) } + [
            (.a4, .narrow), (.usLetter, .wide)
        ]
        for (paper, margins) in choices {
            let setup = PDFPageSetup(paper: paper, margins: margins)
            let document = try await pdf(source, setup: setup)
            XCTAssertGreaterThan(document.pageCount, 1)
            for index in 0..<document.pageCount {
                let page = try XCTUnwrap(document.page(at: index))
                let size = page.bounds(for: .mediaBox).size
                XCTAssertEqual(size.width, paper.size.width, accuracy: 0.5, "\(paper)")
                XCTAssertEqual(size.height, paper.size.height, accuracy: 0.5, "\(paper)")
                let area = setup.textArea
                let text = bounds(ofTextIn: page, above: area.minY)
                XCTAssertEqual(text.minX, area.minX, accuracy: 2, "\(paper) \(margins)")
                XCTAssertGreaterThan(text.maxX, area.maxX - 40, "\(paper) \(margins)")
                XCTAssertLessThanOrEqual(text.maxX, area.maxX + 1, "\(paper) \(margins)")
                XCTAssertLessThanOrEqual(text.maxY, area.maxY + 1, "\(paper) \(margins)")
                XCTAssertGreaterThan(text.maxY, area.maxY - 30, "\(paper) \(margins)")
            }
        }
    }

    func testNumbersStandInTheBottomMarginFromTwoPagesOn() async throws {
        let long = String(repeating: filler + "\n\n", count: 60)
        let setup = PDFPageSetup(paper: .a4)
        let numbered = try await pdf(long, setup: setup)
        XCTAssertGreaterThan(numbered.pageCount, 1)
        for index in 0..<numbered.pageCount {
            let page = try XCTUnwrap(numbered.page(at: index))
            XCTAssertEqual(textInBottomMargin(of: page, setup), "\(index + 1)")
            let number = try XCTUnwrap(selection(inBottomMarginOf: page, setup)).bounds(for: page)
            XCTAssertEqual(number.midX, page.bounds(for: .mediaBox).midX, accuracy: 1)
        }

        let short = try await pdf("# One page\n\nA few words.", setup: setup)
        XCTAssertEqual(short.pageCount, 1)
        XCTAssertEqual(textInBottomMargin(of: try XCTUnwrap(short.page(at: 0)), setup), "")

        var plain = setup
        plain.numbersPages = false
        let unnumbered = try await pdf(long, setup: plain)
        XCTAssertEqual(unnumbered.pageCount, numbered.pageCount)
        for index in 0..<unnumbered.pageCount {
            XCTAssertEqual(textInBottomMargin(of: try XCTUnwrap(unnumbered.page(at: index)), setup), "")
        }
    }

    /// Everything that changes the height of a page stands between the links: a
    /// picture, a formula, a table over several pages, code, and Chinese text.
    func testLinksAndBookmarksAreWhereTheirTextIs() async throws {
        let words = (1...100).map { "word\($0)" }.joined(separator: " ")
        let rows = (1...45).map { "| Point \($0) | [row \($0)](https://example.com/row/\($0)) |" }
        let source = """
        # Survey of $E = mc^2$

        See [the guide](https://example.com/guide?a=1&b=2) and [the last part](#最后).

        ![Coast](\(picture()))

        ## Method

        $$
        \\sum_{i=1}^{n} \\frac{c_i}{A}
        $$

        \((1...5).map { "Before. [\(words)](https://example.com/long/\($0)) After." }.joined(separator: "\n\n"))

        | Place | Link |
        | --- | --- |
        \(rows.joined(separator: "\n"))

        ```swift
        let tide = "low"
        ```

        #### 最后

        详细方法请参见[调查方法](#method)，原始数据可以从[资料库](https://example.com/data)下载。[Nowhere](#missing)

        # End
        """
        let document = try await pdf(source, setup: PDFPageSetup(paper: .a5))

        var linked: [String: String] = [:]
        var pagesOfLongLinks: [String: Set<Int>] = [:]
        for index in 0..<document.pageCount {
            let page = try XCTUnwrap(document.page(at: index))
            for link in page.annotations {
                let goal = link.url?.absoluteString ?? link.destination.map { "#" + firstLine(at: $0) } ?? "nothing"
                linked[goal, default: ""] += readable(page.selection(for: link.bounds)?.string)
                if goal.contains("/long/") { pagesOfLongLinks[goal, default: []].insert(index) }
            }
        }
        var expected = [
            "https://example.com/guide?a=1&b=2": "theguide", "https://example.com/data": "资料库",
            "#最后": "thelastpart", "#Method": "调查方法"
        ]
        for row in 1...45 { expected["https://example.com/row/\(row)"] = "row\(row)" }
        for number in 1...5 { expected["https://example.com/long/\(number)"] = readable(words) }
        XCTAssertEqual(linked, expected)
        XCTAssertTrue(pagesOfLongLinks.values.contains { $0.count == 2 }, "a link continues on the next page")

        XCTAssertEqual(entries(of: document.outlineRoot), [
            "Survey of E = mc^2", "  Method", "    最后", "End"
        ])
        for entry in bookmarks(of: document.outlineRoot).dropFirst() {
            let destination = try XCTUnwrap(entry.destination)
            XCTAssertEqual(firstLine(at: destination), readable(entry.label), "\(entry.label ?? "")")
        }
    }

    func testPageBreaks() async throws {
        let source = """
        ---
        title: Breaks
        ---

        # One

        Before.

        <div style="page-break-after:always"></div>

        After.

        <div style="break-after: page"></div>

        # Two

        ## Part

        Text.

        # Three

        <div style="page-break-after: always;"></div>
        """
        var setup = PDFPageSetup(paper: .a5)
        let asWritten = try await pdf(source, setup: setup)
        XCTAssertEqual(asWritten.pageCount, 3, "a break at the end does not add an empty page")
        XCTAssertTrue(asWritten.page(at: 1)?.string?.hasPrefix("After.") == true)

        setup.startsHeadingsOnNewPage = true
        let divided = try await pdf(source, setup: setup)
        let firstLines = (0..<divided.pageCount).map {
            divided.page(at: $0)?.string?.components(separatedBy: .newlines).first
        }
        XCTAssertEqual(firstLines, ["title: Breaks", "After.", "Two", "Three"], "no page is empty")
    }

    func testInformationComesFromTheFrontMatter() async throws {
        let source = """
        ---
        title: "Shore Survey"
        author: Lin Yue
        subject: Intertidal species
        keywords: [survey, "rocky shore"]
        ---

        Text.
        """
        let document = try await pdf(source, title: "file name")
        let attributes = try XCTUnwrap(document.documentAttributes)
        XCTAssertEqual(attributes[PDFDocumentAttribute.titleAttribute] as? String, "Shore Survey")
        XCTAssertEqual(attributes[PDFDocumentAttribute.authorAttribute] as? String, "Lin Yue")
        XCTAssertEqual(attributes[PDFDocumentAttribute.subjectAttribute] as? String, "Intertidal species")
        XCTAssertEqual(attributes[PDFDocumentAttribute.keywordsAttribute] as? [String], ["survey", "rocky shore"])

        let plain = try await pdf("Text.", title: "file name")
        let plainAttributes = try XCTUnwrap(plain.documentAttributes)
        XCTAssertEqual(plainAttributes[PDFDocumentAttribute.titleAttribute] as? String, "file name")
        XCTAssertNil(plainAttributes[PDFDocumentAttribute.authorAttribute])
        XCTAssertNil(plain.outlineRoot)
    }

    /// WebKit leaves a heading at the end of a page and its text on the next one.
    func testAHeadingIsOnThePageOfItsText() async throws {
        let sections = (1...70).map { number in
            let level = String(repeating: "#", count: number % 3 + 1)
            let body = number % 5 == 0
                ? "- Body\(number)x item\n- more"
                : "Body\(number)x. "
                    + String(repeating: filler, count: number % 7 + 1)
            return "\(level) Heading\(number)x\n\n\(body)"
        }
        let document = try await pdf(sections.joined(separator: "\n\n"), setup: PDFPageSetup(paper: .a5))
        for number in 1...70 {
            let heading = try XCTUnwrap(
                document.findString("Heading\(number)x", withOptions: .literal).first?.pages
                    .first
            )
            let body = try XCTUnwrap(document.findString("Body\(number)x", withOptions: .literal).first?.pages.first)
            XCTAssertEqual(document.index(for: heading), document.index(for: body), "section \(number)")
        }
    }

    /// The line belongs to the notes and was alone at the end of a page.
    func testTheLineAboveTheFootnotesIsOnThePageOfTheFirstNote() async throws {
        var pages: Set<Int> = []
        for lines in 15...23 {
            let body = (1...lines).map { "Line \($0)." }.joined(separator: "\\\n")
            let document = try await pdf(
                "\(body)[^a]\n\n[^a]: The first note.", setup: PDFPageSetup(paper: .a5, numbersPages: false)
            )
            let note = try XCTUnwrap(document.findString("first note", withOptions: .literal).first)
            let page = try XCTUnwrap(note.pages.first)
            let top = page.bounds(for: .mediaBox).height - note.bounds(for: page).maxY
            let pixel = try pixels(of: page)
            // From the note up: the line is the first thing that is not white.
            let line = (Int(top) - 40..<Int(top) - 2).contains { y in pixel(120, y) != [255, 255, 255] }
            XCTAssertTrue(line, "\(lines) lines, page \(document.index(for: page) + 1)")
            pages.insert(document.index(for: page))
        }
        XCTAssertEqual(pages, [0, 1], "the notes reach the end of the page")
    }

    /// Places are measured with colors, which must be gone from the finished pages.
    /// WebKit can also draw a page before it has decoded a picture on it.
    func testPagesShowOnlyTheDocument() async throws {
        let source = "# Coast\n\n[Link](https://example.com)\n\n![Coast](\(picture()))\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n"
        let document = try await pdf(source, setup: PDFPageSetup(paper: .a4))
        XCTAssertEqual(document.pageCount, 1)
        XCTAssertEqual(readable(document.string), "CoastLinkAB12")
        let page = try XCTUnwrap(document.page(at: 0))
        XCTAssertEqual(page.annotations.count, 1)
        let pixel = try pixels(of: page)
        XCTAssertEqual(pixel(10, 10), [255, 255, 255])
        XCTAssertEqual(pixel(300, 800), [255, 255, 255], "below the text")
        let color = pixel(300, 300)
        XCTAssertGreaterThan(color[0], 180, "the picture is orange: \(color)")
        XCTAssertLessThan(color[2], 90, "the picture is orange: \(color)")
    }

    func testColumnLabelsAreRepeatedOnEachPageOfATable() async throws {
        let rows = (1...42).map { String(format: "STATION-%03d", $0) }
        let table = (["| Station name | Log entry | Count |", "| --- | --- | ---: |"] +
            rows.map { name in
                let note = name == rows.last
                    ? "[Station detail](https://example.com/station/42)"
                    : "A note that stays with this row."
                return "| \(name) | \(note) | 3 |"
            }).joined(separator: "\n")
        let source = "# Field log\n\nNotes before the table.\n\n\(table)\n\n## Next steps\n\nNotes after the table."

        let document = try await pdf(source)

        try assertRepeatedHeaders(["Station name", "Log entry", "Count"], for: rows, in: document)
        let links = (0..<document.pageCount).compactMap { document.page(at: $0) }.flatMap(\.annotations)
        XCTAssertEqual(links.map { $0.url?.absoluteString }, ["https://example.com/station/42"])
        let text = try XCTUnwrap(document.string)
        for row in rows {
            XCTAssertEqual(text.components(separatedBy: row).count, 2, "Expected exactly one occurrence of \(row)")
        }
        XCTAssertTrue(text.contains("Notes before the table."))
        XCTAssertTrue(text.contains("Notes after the table."))
    }

    func testSuccessiveTablesWithWrappedRowsFillTheirPages() async throws {
        let morning = (1...34).map { String(format: "AM%03d", $0) }
        let evening = (1...39).map { String(format: "PM%03d", $0) }
        let night = (1...39).map { String(format: "NI%03d", $0) }
        let morningLabels = ["Morning", "Observation", "Depth"]
        let eveningLabels = ["Evening", "Condition", "Samples"]
        let nightLabels = ["Night", "Lamp", "Amount"]
        func table(_ rows: [String], labels: [String]) -> String {
            let contents = rows.enumerated().map { index, name in
                let detail = String(repeating: "Rising water covered the lower tide pools. ", count: index % 4 + 1)
                return "| \(name) | \(detail.trimmingCharacters(in: .whitespaces)) | 6 |"
            }
            return (["| \(labels.joined(separator: " | ")) |", "| --- | --- | ---: |"] + contents)
                .joined(separator: "\n")
        }
        let source = """
        # Tide chart

        \(String(repeating: "Before the first survey, we checked the tide chart and marked the trail. ", count: 36))

        \(table(morning, labels: morningLabels))

        ## Wait for the tide

        Work paused at noon to charge the camera.

        \(table(evening, labels: eveningLabels))

        \(table(night, labels: nightLabels))

        | Short reference | Status |
        | --- | --- |
        | Key | Returned |

        End of the field notes.
        """
        let setup = PDFPageSetup(paper: .a4)
        let document = try await pdf(source, setup: setup)

        try assertRepeatedHeaders(morningLabels, for: morning, in: document)
        try assertRepeatedHeaders(eveningLabels, for: evening, in: document)
        try assertRepeatedHeaders(nightLabels, for: night, in: document)
        let text = try XCTUnwrap(document.string)
        XCTAssertEqual(text.components(separatedBy: "Short reference").count, 2)
        XCTAssertTrue(text.contains("Work paused at noon to charge the camera."))
        XCTAssertTrue(text.contains("End of the field notes."))
        for row in morning + evening + night {
            XCTAssertEqual(text.components(separatedBy: row).count, 2, "Expected exactly one occurrence of \(row)")
        }
        // Dividing one table moves the next one, whose breaks have to follow. The
        // highest row may not fit any more. Its height depends on the system. The
        // text of the last row ends up to 16 points above the end of the row.
        let highest = try highestRow([morning, evening, night], in: document)
        for index in 0..<document.pageCount - 1 {
            let lowest = bounds(ofTextIn: try XCTUnwrap(document.page(at: index)), above: setup.margins.width)
            XCTAssertLessThan(
                lowest.minY, setup.margins.width + highest + 16,
                "page \(index + 1) is not full, the highest row has \(highest)"
            )
        }
    }

    // MARK: Reading a file

    private func pdf(
        _ source: String, title: String = "Title", setup: PDFPageSetup = PDFPageSetup()
    ) async throws -> PDFDocument {
        #if os(macOS)
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["RUN_WEBKIT_PDF_EXPORT_TEST"] == "1",
            "WKWebView PDF printing requires a windowed AppKit run loop; set RUN_WEBKIT_PDF_EXPORT_TEST=1."
        )
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        try await MarkdownPDFExporter.writePDF(from: source, title: title, to: url, setup: setup)
        #else
        let url = try await DocumentExport.pdfFileURL(source: source, title: title, documentURL: nil, setup: setup)
        defer { try? FileManager.default.removeItem(at: url) }
        #endif
        return try XCTUnwrap(PDFDocument(data: Data(contentsOf: url)))
    }

    /// Text without its spaces, because a line break may stand for one. The Mac
    /// writes some Chinese characters with the code points of their radicals.
    private func readable(_ text: String?) -> String {
        (text ?? "").precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace }
    }

    private func bounds(ofTextIn page: PDFPage, above bottom: CGFloat) -> CGRect {
        let text = (page.string ?? "") as NSString
        return (0..<text.length).reduce(CGRect.null) { result, index in
            let bounds = page.characterBounds(at: index)
            guard bounds.width > 0, bounds.midY > bottom,
                  !readable(text.substring(with: NSRange(location: index, length: 1))).isEmpty else { return result }
            return result.union(bounds)
        }
    }

    private func selection(inBottomMarginOf page: PDFPage, _ setup: PDFPageSetup) -> PDFSelection? {
        page.selection(for: CGRect(x: 0, y: 0, width: setup.paper.size.width, height: setup.margins.width - 1))
    }

    private func textInBottomMargin(of page: PDFPage, _ setup: PDFPageSetup) -> String {
        readable(selection(inBottomMarginOf: page, setup)?.string)
    }

    /// What a reader sees first after a jump: the line below the top of the window.
    private func firstLine(at destination: PDFDestination) -> String {
        guard let page = destination.page else { return "" }
        let width = page.bounds(for: .mediaBox).width
        for depth in stride(from: CGFloat(12), to: 80, by: 4) {
            let strip = CGRect(x: 0, y: destination.point.y - depth, width: width, height: depth)
            let text = readable(page.selection(for: strip)?.string)
            if !text.isEmpty { return text }
        }
        return ""
    }

    private func bookmarks(of outline: PDFOutline?) -> [PDFOutline] {
        guard let outline else { return [] }
        return (0..<outline.numberOfChildren).compactMap { outline.child(at: $0) }
            .flatMap { [$0] + bookmarks(of: $0) }
    }

    private func entries(of outline: PDFOutline?, indent: String = "") -> [String] {
        guard let outline else { return [] }
        return (0..<outline.numberOfChildren).compactMap { outline.child(at: $0) }
            .flatMap { [indent + ($0.label ?? "")] + entries(of: $0, indent: indent + "  ") }
    }

    /// Reads a color by its distance from the left and the top, in points.
    private func pixels(of page: PDFPage) throws -> (Int, Int) -> [Int] {
        let size = page.bounds(for: .mediaBox).size
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        page.draw(with: .mediaBox, to: context)
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return { x, y in
            withExtendedLifetime(context) {
                (0..<3).map { Int(bytes[y * context.bytesPerRow + x * 4 + $0]) }
            }
        }
    }

    /// A photo-sized orange picture as an address, which is wider than the page.
    private func picture() -> String {
        let context = CGContext(
            data: nil, width: 3600, height: 2000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        )!
        context.setFillColor(red: 0.95, green: 0.6, blue: 0.1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 3600, height: 2000))
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return "data:image/png;base64,\((data as Data).base64EncodedString())"
    }

    /// The largest distance from one row to the next one on the same page.
    private func highestRow(_ tables: [[String]], in document: PDFDocument) throws -> CGFloat {
        var highest: CGFloat = 0
        for rows in tables {
            var last: (page: PDFPage, top: CGFloat)?
            for row in rows {
                let found = try XCTUnwrap(document.findString(row, withOptions: .literal).first)
                let page = try XCTUnwrap(found.pages.first)
                let top = found.bounds(for: page).maxY
                if let last, last.page === page { highest = max(highest, last.top - top) }
                last = (page, top)
            }
        }
        return highest
    }

    private func assertRepeatedHeaders(
        _ labels: [String], for rows: [String], in document: PDFDocument
    ) throws {
        let tablePages = (0..<document.pageCount)
            .compactMap { document.page(at: $0) }
            .filter { $0.string?.contains(rows[0].dropLast(3)) == true }
        XCTAssertGreaterThan(tablePages.count, 1, "The fixture must span multiple pages.")
        var columnPositions: [String: CGFloat] = [:]
        for page in tablePages {
            let pageText = try XCTUnwrap(page.string)
            let firstRow = try XCTUnwrap(rows.first(where: { pageText.contains($0) }))
            let firstRowBounds = try XCTUnwrap(document.findString(firstRow, withOptions: .literal).first)
                .bounds(for: page)
            // PDFKit may read one column at a time. Use page coordinates to
            // verify all the labels are physically above the first body row.
            for label in labels {
                let matches = document.findString(label, withOptions: .literal).filter { $0.pages.contains(page) }
                XCTAssertEqual(matches.count, 1, "Expected one \(label) on page \(page.label ?? "?")")
                let bounds = try XCTUnwrap(matches.first).bounds(for: page)
                XCTAssertGreaterThan(bounds.midY, firstRowBounds.midY, "The label belongs above the data")
                if let firstX = columnPositions[label] {
                    XCTAssertEqual(bounds.minX, firstX, accuracy: 1, "A continuation shifted the \(label) column")
                } else {
                    columnPositions[label] = bounds.minX
                }
            }
        }
    }
}

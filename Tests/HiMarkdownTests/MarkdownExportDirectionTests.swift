import AppKit
import MarkdownCore
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport

/// Exported documents start right-to-left text at the right, as the editor does.
final class MarkdownExportDirectionTests: XCTestCase {
    private let hello = "\u{645}\u{631}\u{62D}\u{628}\u{627}"
    private let shalom = "\u{5E9}\u{5DC}\u{5D5}\u{5DD}"

    private var mixedText: String {
        "# \(hello)\n\nEnglish\n\n**\(shalom)** word\n\n> \(hello)\n\n- \(hello)\n\n```\n// \(hello)\n```\n"
    }

    private func table(_ first: String, _ second: String) -> String {
        "| \(first) | \(second) |\n| --- | :-- |\n| 1 | \(first) |\n"
    }

    // MARK: - HTML

    func testHTMLMarksTheOuterElementOfRightToLeftText() {
        let html = MarkdownHTMLExporter.htmlBody(
            from: mixedText + "\n`code` \(hello)\n\n1. \(hello)\n\n   \(shalom)\n\n\(hello)[^a]\n\n[^a]: \(shalom)\n"
        )
        for tag in ["<h1 dir=\"rtl\"", "<p dir=\"rtl\"><strong>", "<blockquote dir=\"rtl\"><p>", "<ul dir=\"rtl\"><li>",
                    "<p dir=\"rtl\"><code", "<ol dir=\"rtl\"><li>", "<section dir=\"rtl\" class=\"footnotes\">"] {
            XCTAssertTrue(html.contains(tag), "\(tag) is missing in \(html)")
        }
        XCTAssertTrue(html.contains("<p>English</p>"))
        XCTAssertFalse(html.contains("<pre dir"))
        XCTAssertEqual(html.components(separatedBy: " dir=").count - 1, 8)
    }

    func testHTMLMirrorsATableAndAContentsList() {
        XCTAssertTrue(MarkdownHTMLExporter.htmlBody(from: table(hello, "B")).hasPrefix("<table dir=\"rtl\""))
        XCTAssertFalse(MarkdownHTMLExporter.htmlBody(from: table("B", hello)).contains(" dir="))
        XCTAssertTrue(MarkdownHTMLExporter.htmlBody(from: "[toc]\n\n# \(hello)\n").hasPrefix("<nav dir=\"rtl\""))
    }

    func testEveryListOfARunHasItsOwnDirection() {
        let html = MarkdownHTMLExporter.htmlBody(from: "- a\n  - \(hello)\n\n3. \(hello)\n   - b\n\n- [ ] \(shalom)\n")
        XCTAssertEqual(html.components(separatedBy: " dir=").count - 1, 2)
        XCTAssertTrue(html.hasPrefix("<ul><li>a<ul>"))
        XCTAssertTrue(html.contains("<ol dir=\"rtl\" start=\"3\">"))
        XCTAssertTrue(html.contains("<ul dir=\"rtl\" class=\"task-list\">"))
    }

    func testRawHTMLIsNotChanged() {
        XCTAssertFalse(MarkdownHTMLExporter.htmlBody(from: "<div>\n\(hello)\n</div>\n").contains("dir="))
    }

    // MARK: - EPUB

    func testABookInARightToLeftLanguageTurnsItsPagesTheOtherWay() async throws {
        let arabic = String(
            repeating: "\u{647}\u{630}\u{627} \u{643}\u{62A}\u{627}\u{628} \u{62C}\u{62F}\u{64A}\u{62F}. ",
            count: 12
        )
        let book = try await package(from: arabic)
        XCTAssertTrue(book.contains("<spine page-progression-direction=\"rtl\">"))
        XCTAssertTrue(book.contains("border-inline-start"))
        let english = try await package(from: "This is an ordinary English book with some text in it.")
        XCTAssertTrue(english.contains("<spine>"))
        XCTAssertFalse(english.contains("border-inline-start"))
    }

    /// The archive stores its parts without compression.
    private func package(from source: String) async throws -> String {
        let data = await MarkdownEPUBExporter.epubData(from: source, title: "Book")
        return String(decoding: try XCTUnwrap(data), as: UTF8.self)
    }

    // MARK: - Word

    func testWordReadsTheDirectionOfEachParagraph() throws {
        let text = try importedWord(mixedText)
        let paragraphs = styles(of: text)
        for word in [hello, shalom] {
            XCTAssertEqual(paragraphs[word]?.baseWritingDirection, .rightToLeft)
        }
        XCTAssertNotEqual(paragraphs["English"]?.baseWritingDirection, .rightToLeft)
        XCTAssertNotEqual(paragraphs["//"]?.baseWritingDirection, .rightToLeft)
    }

    func testWordMarksRunsAndKeepsTheOrderOfProperties() {
        let xml = MarkdownDOCXExporter.applyingWritingDirection(
            to: "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/><w:ind w:left=\"480\"/></w:pPr>"
                + "<w:r><w:rPr><w:b/></w:rPr><w:t xml:space=\"preserve\">&quot;\(hello)&quot;</w:t></w:r>"
                + "<w:r><w:t xml:space=\"preserve\"> English</w:t></w:r></w:p>"
                + "<w:p><w:r><w:t xml:space=\"preserve\">\(shalom)</w:t></w:r></w:p>"
        )
        XCTAssertEqual(
            xml,
            "<w:p><w:pPr><w:pStyle w:val=\"Quote\"/><w:bidi/><w:ind w:left=\"480\"/></w:pPr>"
                + "<w:r><w:rPr><w:b/><w:bCs/><w:rtl/></w:rPr><w:t xml:space=\"preserve\">&quot;\(hello)&quot;</w:t></w:r>"
                + "<w:r><w:t xml:space=\"preserve\"> English</w:t></w:r></w:p>"
                + "<w:p><w:pPr><w:bidi/></w:pPr><w:r><w:rPr><w:rtl/></w:rPr>"
                + "<w:t xml:space=\"preserve\">\(shalom)</w:t></w:r></w:p>"
        )
    }

    func testWordMirrorsATableAndKeepsStatedAlignments() throws {
        let source = table(hello, "B")
        let rows = wordBody(source)
        XCTAssertTrue(rows.contains("<w:tblPr><w:bidiVisual/><w:tblW"))
        // The digit runs from the left and stands at the right. The stated left column holds
        // right-to-left text, whose line ends at the left.
        XCTAssertTrue(rows.contains("<w:p><w:pPr><w:jc w:val=\"right\"/></w:pPr><w:r><w:t xml:space=\"preserve\">1<"))
        XCTAssertTrue(rows.contains("<w:pPr><w:bidi/><w:jc w:val=\"right\"/></w:pPr>"))
    }

    private func wordBody(_ source: String) -> String {
        let builder = MarkdownDOCXExporter.DocumentBuilder(
            parsed: MarkdownParser().parse(source), syntaxOptions: .default
        )
        return MarkdownDOCXExporter.applyingWritingDirection(to: builder.buildDocumentXML())
    }

    private func importedWord(_ source: String) throws -> NSAttributedString {
        try NSAttributedString(
            data: try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source)),
            options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil
        )
    }

    func testACalloutLabelIsAtTheSideOfItsText() throws {
        for (body, expected) in [(hello, true), ("Text", false)] {
            let source = "> [!NOTE]\n> \(body)\n"
            for text in [try importedWord(source), try importedRTF(source)] {
                let label = styles(of: text).first { $0.key.uppercased() == "NOTE" }?.value
                XCTAssertEqual(label?.baseWritingDirection == .rightToLeft, expected)
            }
        }
    }

    // MARK: - RTF

    func testRTFReadsTheDirectionOfEachParagraph() throws {
        let link = "[\(shalom)](https://example.com)"
        let source = mixedText + "\n`code` \(hello)\n\n\(link)\n\nLast \(hello)\n"
        let text = try importedRTF(source)
        let paragraphs = styles(of: text)
        for word in [hello, shalom, "code"] {
            XCTAssertEqual(paragraphs[word]?.baseWritingDirection, .rightToLeft, word)
            XCTAssertEqual(paragraphs[word]?.alignment, .right, word)
        }
        for word in ["English", "Last", "//"] {
            XCTAssertNotEqual(paragraphs[word]?.baseWritingDirection, .rightToLeft, word)
        }
        XCTAssertEqual(text.string.components(separatedBy: hello).count, 7)
    }

    func testRTFMirrorsATable() throws {
        let rtf = String(decoding: try XCTUnwrap(MarkdownRTFExporter.rtfData(from: table(hello, "B"))), as: UTF8.self)
        XCTAssertEqual(rtf.components(separatedBy: "\\trowd\\rtlrow").count, 3)
        XCTAssertTrue(rtf.contains("\\pard\\intbl\\qr 1\\cell"))
        XCTAssertTrue(rtf.contains("\\pard\\rtlpar\\intbl\\ql "))
    }

    func testTextWithoutRightToLeftLettersHasNoDirectionInAnyFormat() throws {
        let source = "# Title\n\n> Quote\n\n- item\n\n" + table("a", "b")
        XCTAssertFalse(MarkdownHTMLExporter.htmlBody(from: source).contains(" dir="))
        let rtf = String(decoding: try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source)), as: UTF8.self)
        XCTAssertFalse(rtf.contains("rtl"))
        let xml = wordBody(source)
        XCTAssertFalse(xml.contains("bidi") || xml.contains("rtl"))
    }

    private func importedRTF(_ source: String) throws -> NSAttributedString {
        try NSAttributedString(
            data: try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source)),
            options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil
        )
    }

    /// The style of the last paragraph that starts with each word.
    private func styles(of text: NSAttributedString) -> [String: NSParagraphStyle] {
        var result: [String: NSParagraphStyle] = [:]
        let source = text.string as NSString
        source
            .enumerateSubstrings(
                in: NSRange(location: 0, length: source.length),
                options: .byParagraphs
            ) { line, range, _, _ in
                guard let word = line?.split(whereSeparator: \.isWhitespace).first else { return }
                result[String(word)] = text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil)
                    as? NSParagraphStyle
            }
        return result
    }
}

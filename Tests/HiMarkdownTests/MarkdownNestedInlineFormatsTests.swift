import AppKit
import EditorKit
import MarkdownCore
import MarkdownExport
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Every inline format keeps its look inside every other one, in the editor and in each export.
@MainActor
final class MarkdownNestedInlineFormatsTests: XCTestCase {
    private struct Format {
        let name: String
        let open: String
        let close: String
    }

    private static let formats = [
        Format(name: "bold", open: "**", close: "**"), Format(name: "italic", open: "*", close: "*"),
        Format(name: "bold italic", open: "***", close: "***"), Format(name: "strikethrough", open: "~~", close: "~~"),
        Format(name: "highlight", open: "==", close: "=="), Format(name: "u", open: "<u>", close: "</u>"),
        Format(name: "kbd", open: "<kbd>", close: "</kbd>"), Format(name: "sub", open: "<sub>", close: "</sub>"),
        Format(name: "sup", open: "<sup>", close: "</sup>"), Format(name: "ins", open: "<ins>", close: "</ins>"),
        Format(name: "link", open: "[", close: "](https://a.b)")
    ]
    /// Formats whose content is one word, so that they are only used as the inner one.
    private static let leaves = [
        Format(name: "subscript", open: "~", close: "~"), Format(name: "superscript", open: "^", close: "^"),
        Format(name: "code", open: "`", close: "`"), Format(name: "wikilink", open: "[[", close: "]]")
    ]

    private static var pairs: [(outer: Format, inner: Format)] {
        formats.flatMap { outer in
            (formats + leaves).filter { inner in
                // A link holds no other link.
                inner.name != outer.name && !(outer.name == "link" && inner.name == "wikilink")
            }.map { (outer, $0) }
        }
    }

    func testEveryFormatInsideEveryOtherHidesItsMarkup() {
        for (outer, inner) in Self.pairs {
            let source = "Some \(outer.open)aaa \(inner.open)word\(inner.close) bbb\(outer.close) here."
            XCTAssertEqual(shown(source), "Some aaa word bbb here.", source)
        }
    }

    func testTableCellsShowTheSameFormats() {
        let renderer = MarkdownAttributeRenderer()
        for (outer, inner) in Self.pairs {
            let source = "Some \(outer.open)aaa \(inner.open)word\(inner.close) bbb\(outer.close) here."
            let cell = renderer.styledTableCell(source, isHeader: false)
            XCTAssertEqual(shown(in: cell), "Some aaa word bbb here.", source)
            let expected = look("Some \(outer.open)aaa word bbb\(outer.close) here.")
                .union(look("Some \(inner.open)word\(inner.close) here."))
                // Cells have no badges, and links in them no line.
                .subtracting(["monospaced", "badge", "code", "underline"])
            let missing = expected.subtracting(look(in: cell))
            XCTAssertTrue(missing.isEmpty, "\(source) lost \(missing.sorted()) in a cell")
            // The field that edits the cell hides the same markup.
            let draft = renderer.styledTableCellDraft(
                source, isHeader: false, syntax: MarkdownTableDraftSyntax(source: source, parser: renderer.parser),
                revealedSpans: [], scale: 1
            )
            XCTAssertEqual(shown(in: draft), "Some aaa word bbb here.", "draft of \(source)")
        }
        for (source, text) in [
            ("**a :smile: b**", "a \u{1F604} b"), ("a [[Page|word]] b", "a word b"), ("a #tag b", "a tag b"),
            ("a[^1] b", "a1 b"), ("**a \\* b** https://a.b/~c~/d", "a * b https://a.b/~c~/d")
        ] {
            XCTAssertEqual(shown(in: renderer.styledTableCell(source, isHeader: false)), text)
        }
    }

    func testTheInnerFormatAddsToTheOuterOne() {
        for (outer, inner) in Self.pairs {
            let both = "Some \(outer.open)aaa \(inner.open)word\(inner.close) bbb\(outer.close) here."
            let missing = look("Some \(outer.open)aaa word bbb\(outer.close) here.")
                .union(look("Some \(inner.open)word\(inner.close) here.")).subtracting(look(both))
            // Raised, lowered and code text have one font of their own.
            XCTAssertTrue(missing.subtracting(["monospaced"]).isEmpty, "\(both) lost \(missing.sorted())")
        }
    }

    func testExportsAndPlainTextLeaveNoMarkup() throws {
        for (outer, inner) in Self.pairs {
            let source = "Some \(outer.open)aaa \(inner.open)word\(inner.close) bbb\(outer.close) here."
            let expected = "Some aaa word bbb here."
            let html = MarkdownHTMLExporter.htmlBody(from: source)
            XCTAssertEqual(
                html.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                expected, html
            )
            XCTAssertEqual(MarkdownTextExtractor.plainContent(of: source), expected, "text of \(source)")
            let rtf = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
            let docx = try XCTUnwrap(MarkdownDOCXExporter.docxData(from: source))
            for (data, type) in [(rtf, NSAttributedString.DocumentType.rtf), (docx, .officeOpenXML)] {
                let text = try NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil)
                XCTAssertEqual(
                    text.string.trimmingCharacters(in: .whitespacesAndNewlines), expected,
                    "\(type.rawValue) of \(source)"
                )
            }
        }
    }

    func testEscapesAndAddressesInsideAFormat() {
        for format in Self.formats {
            XCTAssertEqual(
                shown("Some \(format.open)a \\* b\(format.close) here."), "Some a * b here.", "escape in \(format.name)"
            )
        }
        for format in Self.formats where format.name != "link" {
            for (address, text, destination) in [
                ("https://a.b/c", "https://a.b/c", "https://a.b/c"), (
                    "<https://a.b/c>",
                    "https://a.b/c",
                    "https://a.b/c"
                ),
                ("me@example.com", "me@example.com", "mailto:me@example.com"), (
                    "www.a.bc",
                    "www.a.bc",
                    "http://www.a.bc"
                )
            ] {
                let source = "Some \(format.open)a \(address) b\(format.close) here."
                XCTAssertEqual(shown(source), "Some a \(text) b here.", source)
                let location = (source as NSString).range(of: text).location + 2
                XCTAssertEqual(
                    MarkdownLinkActivationResolver.destination(in: source, characterLocation: location), destination,
                    source
                )
                XCTAssertTrue(look(source, word: text).contains("underline"), source)
            }
        }
    }

    func testPicturesInsideAFormatAreDrawnAndCoverTheirSource() throws {
        for format in Self.formats {
            for (picture, isGlyph) in [
                (":smile:", true), ("$x+1$", true), ("<ruby>字<rt>zì</rt></ruby>", true),
                ("![alt](data:image/png;base64,\(Self.dot))", false)
            ] {
                let source = "Some \(format.open)a \(picture) b\(format.close) here."
                XCTAssertEqual(shown(source), "Some a  b here.", source.prefix(60).description)
                let rendered = rendered(source)
                let whole = (source as NSString).range(of: picture)
                var found = false
                rendered.enumerateAttribute(
                    isGlyph ? .hiMarkdownInlineImageGlyph : .hiMarkdownImagePreview, in: whole
                ) { value, _, _ in if value != nil { found = true } }
                XCTAssertTrue(found, source.prefix(60).description)
            }
        }
    }

    func testOneMarkerCharacterInTheTextDoesNotEndAFormat() {
        XCTAssertEqual(shown("Some ==x = 1== and ~~5~6 days~~ here."), "Some x = 1 and 5~6 days here.")
        XCTAssertEqual(shown("Some ==[a](https://a.b/?q=1)== here."), "Some a here.")
        XCTAssertTrue(look("Some ==word = 1== here.").contains("highlight"))
        XCTAssertTrue(look("Some ~~word 5~6~~ here.").contains("strikethrough"))
        for literal in ["a == b == c", "a ==== b", "==a", "~~ a ~~", "== a =="] {
            XCTAssertEqual(shown("Some \(literal) here."), "Some \(literal) here.")
        }
        // Two runs beside each other stay two.
        XCTAssertEqual(shown("==a== b ==c== ~~d~~ e ~~f~~"), "a b c d e f")
    }

    func testStatisticsCountWhatIsShown() {
        let plain = DocumentStatistics.compute(for: "Read the guide first, then go on.")
        let formatted = DocumentStatistics
            .compute(for: "Read **the [guide](https://a.b/c d) *first***, then ~~go~~ on.")
        XCTAssertEqual(formatted.words, plain.words)
        XCTAssertEqual(MarkdownTextExtractor.plainContent(of: "**a [b *c*](https://a.b) d**"), "a b c d")
        XCTAssertEqual(MarkdownTextExtractor.plainContent(of: "[![Build](https://a.b/i.png)](https://a.b)"), "Build")
    }

    /// The characters of an address are its own, also when they look like markup.
    func testAnAddressIsShownAsItIs() {
        for address in [
            "https://a.b/~me~/x", "https://a.b/?x==1==2", "https://a.b/x^2^", "https://a.b/:smile:/x",
            "https://a.b/_x_/y", "https://a.b/*x*/y"
        ] {
            XCTAssertEqual(shown("See \(address) now."), "See \(address) now.")
            XCTAssertEqual(shown("See **a \(address) b** now."), "See a \(address) b now.")
            // With the caret in the link, the whole address is there to be edited.
            let source = "See [text](\(address)) now."
            XCTAssertEqual(shown(source, caret: 6), source)
        }
        XCTAssertEqual(shown("Some *em [link*](https://a.b) x."), "Some *em link* x.")
    }

    private static let dot = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJgggAA"

    private func rendered(_ source: String, caret: Int? = nil) -> NSAttributedString {
        MarkdownAttributeRenderer().render(
            source, width: 600, activeRanges: caret.map { [NSRange(location: $0, length: 0)] } ?? []
        )
    }

    private func isHidden(_ attributes: [NSAttributedString.Key: Any]) -> Bool {
        (attributes[.foregroundColor] as? NSColor) == .clear || ((attributes[.font] as? NSFont)?.pointSize ?? 99) < 1
    }

    private func shown(_ source: String, caret: Int? = nil) -> String {
        shown(in: rendered(source, caret: caret))
    }

    private func shown(in rendered: NSAttributedString) -> String {
        var result = ""
        rendered.enumerateAttributes(in: NSRange(location: 0, length: rendered.length)) { attributes, range, _ in
            if !isHidden(attributes) { result += (rendered.string as NSString).substring(with: range) }
        }
        return result
    }

    private func look(_ source: String, word: String = "word") -> Set<String> {
        look(in: rendered(source), word: word)
    }

    private func look(in rendered: NSAttributedString, word: String = "word") -> Set<String> {
        let attributes = rendered.attributes(
            at: (rendered.string as NSString).range(of: word).location, effectiveRange: nil
        )
        var look: Set<String> = []
        if let traits = (attributes[.font] as? NSFont)?.fontDescriptor.symbolicTraits {
            if traits.contains(.bold) { look.insert("bold") }
            if traits.contains(.italic) { look.insert("italic") }
            if traits.contains(.monoSpace) { look.insert("monospaced") }
        }
        if (attributes[.underlineStyle] as? Int ?? 0) != 0 { look.insert("underline") }
        if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { look.insert("strikethrough") }
        // The picture of a table draws the color itself.
        if attributes[.hiMarkdownHighlight] ?? attributes[.backgroundColor] != nil { look.insert("highlight") }
        if attributes[.hiMarkdownInlineCode] != nil { look.insert("code") }
        if attributes[.hiMarkdownKeyBadge] != nil { look.insert("badge") }
        if (attributes[.baselineOffset] as? NSNumber)?.doubleValue ?? 0 != 0 { look.insert("offset") }
        return look
    }
}

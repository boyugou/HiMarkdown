import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownRTFExporterTests: XCTestCase {
    private func rtfString(_ source: String, syntaxOptions: MarkdownSyntaxOptions = .default) throws -> String {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source, syntaxOptions: syntaxOptions))
        return try XCTUnwrap(String(data: data, encoding: .ascii))
    }

    /// The full RTF must be pure ASCII (RTF carries non-ASCII via `\uN?`).
    private func assertASCII(_ data: Data) {
        XCTAssertTrue(data.allSatisfy { $0 < 0x80 }, "RTF must be 7-bit ASCII")
    }

    // MARK: - Entry-point contract

    func testReturnsNonNilForSimpleSource() {
        let data = MarkdownRTFExporter.rtfData(from: "Hello")
        XCTAssertNotNil(data)
        XCTAssertFalse(data?.isEmpty ?? true)
    }

    func testEmptySourceReturnsNil() {
        XCTAssertNil(MarkdownRTFExporter.rtfData(from: ""))
        XCTAssertNil(MarkdownRTFExporter.rtfdData(from: ""))
    }

    func testBeginsWithRTFHeader() throws {
        let rtf = try rtfString("Hello world")
        XCTAssertTrue(rtf.hasPrefix("{\\rtf1"), "unexpected RTF prefix: \(rtf.prefix(20))")
    }

    func testRTFDDataIsAlsoProduced() {
        let data = MarkdownRTFExporter.rtfdData(from: "# Heading\n\nBody")
        XCTAssertNotNil(data)
        XCTAssertFalse(data?.isEmpty ?? true)
    }

    func testOutputIsPureASCII() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "ascii body only"))
        assertASCII(data)
    }

    // MARK: - Round-trip validity

    func testRoundTripLoadsAndPreservesText() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "Hello structured world"))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("Hello structured world"), "decoded: \(decoded.string)")
    }

    func testExportedRTFBodyColorIsDarkRegardlessOfAppearance() throws {
        // RTF carries fixed colors and is typically pasted into a light host
        // document, so the body text color (color-table index 1) must be the
        // light-appearance label color (near-black), not the near-white that a
        // dark-mode `labelColor` would otherwise bake in.
        let rtf = try rtfString("Plain body text.")
        // The first concrete `\colortbl` entry follows the leading `;` sentinel.
        let table = try XCTUnwrap(rtf.range(of: "{\\colortbl;"))
        let after = rtf[table.upperBound...]
        let firstEntry = String(after.prefix(while: { $0 != ";" }))
        XCTAssertTrue(
            firstEntry.contains("\\red0\\green0\\blue0")
                || firstEntry.contains("\\red1\\")
                || firstEntry.contains("\\red2\\"),
            "body color should be dark, got: \(firstEntry)"
        )
        // And the document loads with that color (or the dark default) applied.
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "Plain body text."))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        if let color = decoded.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor,
           let rgb = color.usingColorSpace(.deviceRGB) {
            XCTAssertLessThan(rgb.brightnessComponent, 0.5, "RTF body text should be dark")
        }
    }

    // MARK: - Escaping

    func testBracesAndBackslashAreEscaped() throws {
        let rtf = try rtfString(#"a \ b { c } d"#)
        XCTAssertTrue(rtf.contains(#"\\"#), "backslash should be escaped")
        XCTAssertTrue(rtf.contains(#"\{"#), "open brace should be escaped")
        XCTAssertTrue(rtf.contains(#"\}"#), "close brace should be escaped")
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: #"a \ b { c } d"#))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("{ c }"), "decoded: \(decoded.string)")
        XCTAssertTrue(decoded.string.contains("\\"), "decoded: \(decoded.string)")
    }

    func testCJKEmittedAsUnicodeControlWords() throws {
        let rtf = try rtfString("中文")
        // 中 = U+4E2D = 20013, 文 = U+6587 = 25991 (both < 0x8000, stay positive).
        XCTAssertTrue(rtf.contains("\\u20013?"), "expected \\u20013? for 中")
        XCTAssertTrue(rtf.contains("\\u25991?"), "expected \\u25991? for 文")
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "中文"))
        assertASCII(data)
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("中文"), "decoded: \(decoded.string)")
    }

    func testEmojiEmittedAsSurrogatePair() throws {
        let rtf = try rtfString("party 🎉")
        // 🎉 = U+1F389 -> surrogate pair D83C / DF89 -> signed -10180 / -8311.
        XCTAssertTrue(rtf.contains("\\u-10180?"), "expected high surrogate; rtf tail: \(rtf.suffix(40))")
        XCTAssertTrue(rtf.contains("\\u-8311?"), "expected low surrogate; rtf tail: \(rtf.suffix(40))")
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "party 🎉"))
        assertASCII(data)
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("🎉"), "decoded: \(decoded.string)")
    }

    func testMixedCJKEmojiAndAsciiRoundTrips() throws {
        let source = "Hello 中文 🎉 world"
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
        assertASCII(data)
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertEqual(decoded.string.trimmingCharacters(in: .whitespacesAndNewlines), source)
    }

    // MARK: - Block coverage

    func testFrontMatterRendersInsteadOfBeingDropped() throws {
        // Same gap as the HTML exporter: front matter was bucketed with blank
        // lines and HTML comments, so it silently vanished on export.
        let rtf = try rtfString("---\ntitle: Report\n---\n\n# Body\n")
        XCTAssertTrue(rtf.contains("title: Report"), rtf)
    }

    func testHeadingIsBoldAndLarger() throws {
        let rtf = try rtfString("# Title")
        XCTAssertTrue(rtf.contains("\\b"), "heading should be bold")
        XCTAssertTrue(rtf.contains("\\fs64"), "h1 should use the largest font size")
    }

    func testUnorderedListEmitsBullets() throws {
        let rtf = try rtfString("- a\n- b")
        let bulletCount = rtf.components(separatedBy: "\\bullet").count - 1
        XCTAssertEqual(bulletCount, 2, "expected two bullet items")
    }

    func testOrderedListEmitsNumbers() throws {
        let rtf = try rtfString("1. first\n2. second")
        XCTAssertTrue(rtf.contains("1."), "expected ordinal 1.")
        XCTAssertTrue(rtf.contains("2."), "expected ordinal 2.")
    }

    func testTaskListEmitsCheckboxSymbols() throws {
        let rtf = try rtfString("- [ ] todo\n- [x] done")
        // U+2610 = 9744 (open), U+2611 = 9745 (checked).
        XCTAssertTrue(rtf.contains("\\u9744?"), "expected empty checkbox symbol")
        XCTAssertTrue(rtf.contains("\\u9745?"), "expected checked checkbox symbol")
    }

    func testNumberedTaskListEmitsBothNumbersAndCheckboxes() throws {
        let rtf = try rtfString("5. [ ] Collect\n6. Label\n7. [x] Store")
        XCTAssertTrue(rtf.contains("5. \\u9744?"))
        XCTAssertTrue(rtf.contains("6.\\tab Label"))
        XCTAssertTrue(rtf.contains("7. \\u9745?"))
    }

    func testTaskNumberingRestartsAfterMixedListMarkers() throws {
        let rtf = try rtfString("9. [ ] Start\n- [ ] Interrupt\n20. [x] Restart\n13) [ ] Parenthesis")
        XCTAssertTrue(rtf.contains("9. \\u9744?"))
        XCTAssertTrue(rtf.contains("20. \\u9745?"))
        XCTAssertTrue(rtf.contains("13) \\u9744?"))
    }

    func testCodeBlockUsesMonospaceAndPreservesLines() throws {
        let rtf = try rtfString("```\nlet x = 1\nlet y = 2\n```")
        XCTAssertTrue(rtf.contains("\\f1"), "code should switch to the monospace font")
        XCTAssertTrue(rtf.contains("\\line"), "code lines should be separated by \\line")
    }

    func testThematicBreakEmitsBorderParagraph() throws {
        let rtf = try rtfString("a\n\n---\n\nb")
        XCTAssertTrue(rtf.contains("\\brdrb"), "thematic break should emit a bottom border")
    }

    func testTableUsesRealTableRows() throws {
        let source = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let rtf = try rtfString(source)
        XCTAssertTrue(rtf.contains("\\trowd"), "table should use \\trowd")
        XCTAssertTrue(rtf.contains("\\cell"), "table cells should use \\cell")
        XCTAssertTrue(rtf.contains("\\row"), "table rows should close with \\row")
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        for token in ["A", "B", "1", "2"] {
            XCTAssertTrue(decoded.string.contains(token), "table content missing \(token): \(decoded.string)")
        }
    }

    func testBlockquoteRendersWithIndent() throws {
        let rtf = try rtfString("> quoted line")
        XCTAssertTrue(rtf.contains("\\li360") || rtf.contains("\\brdrl"), "blockquote should be indented or barred")
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "> quoted line"))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("quoted line"))
    }

    func testAlertRendersLabelAndBody() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "> [!NOTE]\n> Pay attention."))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("NOTE"), "decoded: \(decoded.string)")
        XCTAssertTrue(decoded.string.contains("Pay attention."), "decoded: \(decoded.string)")
    }

    func testFootnoteDefinitionAppearsInNotesSection() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "Text.[^1]\n\n[^1]: The note body."))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("The note body."), "decoded: \(decoded.string)")
    }

    func testNotesCountInTheOrderOfTheText() throws {
        let source = """
        First[^b], second[^a] and none[^c].

        [^a]: Note of the second.
        [^b]: Note of the first,

            with a second paragraph.
        [^d]: A note without a reference.
        """
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
        let words = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil)).string
        XCTAssertTrue(words.contains("First1, second2 and none[^c]."), words)
        let first = try XCTUnwrap(words.range(of: "Note of the first,"))
        let more = try XCTUnwrap(words.range(of: "with a second paragraph."))
        let second = try XCTUnwrap(words.range(of: "Note of the second."))
        XCTAssertLessThan(first.lowerBound, more.lowerBound)
        XCTAssertLessThan(more.lowerBound, second.lowerBound)
        XCTAssertFalse(words.contains("without a reference"))
    }

    func testBlockMathDoesNotCrashAndEmitsSource() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "$$\nE = mc^2\n$$"))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("E = mc^2"), "decoded: \(decoded.string)")
    }

    // MARK: - Inline coverage

    func testBoldAndItalicRuns() throws {
        let rtf = try rtfString("**bold** and *italic*")
        XCTAssertTrue(rtf.contains("\\b "), "expected bold run")
        XCTAssertTrue(rtf.contains("\\i "), "expected italic run")
    }

    func testStrikethroughRun() throws {
        let rtf = try rtfString("~~gone~~")
        XCTAssertTrue(rtf.contains("\\strike"), "expected strikethrough run")
    }

    func testInlineCodeUsesMonospace() throws {
        let rtf = try rtfString("call `code()` now")
        XCTAssertTrue(rtf.contains("\\f1"), "inline code should use monospace font")
    }

    func testLinkEmitsHyperlinkField() throws {
        let rtf = try rtfString("[text](https://example.com)")
        XCTAssertTrue(rtf.contains("\\field"), "link should use a hyperlink field")
        XCTAssertTrue(rtf.contains("HYPERLINK \"https://example.com\""), "link destination missing")
    }

    func testDangerousSchemeLinkIsNotAClickableField() throws {
        // A `javascript:` (or other blocked) scheme must not become a clickable
        // HYPERLINK field — it renders as styled but inert text, matching the
        // HTML and DOCX exporters. The link text still appears.
        let rtf = try rtfString("[click](javascript:alert(1))")
        XCTAssertFalse(rtf.contains("HYPERLINK"), "javascript: link must not produce a HYPERLINK field: \(rtf)")
        XCTAssertFalse(rtf.lowercased().contains("javascript"), "dangerous scheme must not be emitted: \(rtf)")
        let decoded = try XCTUnwrap(NSAttributedString(
            rtf: XCTUnwrap(MarkdownRTFExporter.rtfData(from: "[click](javascript:alert(1))")),
            documentAttributes: nil
        ))
        XCTAssertTrue(decoded.string.contains("click"), "link text should survive: \(decoded.string)")
    }

    func testMailtoLinkStillEmitsHyperlinkField() throws {
        let rtf = try rtfString("[mail](mailto:a@b.com)")
        XCTAssertTrue(rtf.contains("HYPERLINK \"mailto:a@b.com\""), rtf)
    }

    func testMathBlockIsLabelledAsEquation() throws {
        let decoded = try XCTUnwrap(NSAttributedString(
            rtf: XCTUnwrap(MarkdownRTFExporter.rtfData(from: "$$\nE = mc^2\n$$")),
            documentAttributes: nil
        ))
        XCTAssertTrue(
            decoded.string.contains("Equation"),
            "math block should carry an Equation caption: \(decoded.string)"
        )
        XCTAssertTrue(decoded.string.contains("E = mc^2"), "LaTeX source should survive: \(decoded.string)")
    }

    func testMermaidBlockIsLabelledAsDiagram() throws {
        let decoded = try XCTUnwrap(NSAttributedString(
            rtf: XCTUnwrap(MarkdownRTFExporter.rtfData(from: "```mermaid\ngraph TD\nA-->B\n```")),
            documentAttributes: nil
        ))
        XCTAssertTrue(
            decoded.string.contains("Diagram (Mermaid)"),
            "mermaid block should carry a diagram caption: \(decoded.string)"
        )
        XCTAssertTrue(decoded.string.contains("graph TD"), "diagram source should survive: \(decoded.string)")
    }

    func testHighlightEmitsBackgroundColor() throws {
        let rtf = try rtfString("==marked==")
        XCTAssertTrue(rtf.contains("\\highlight") || rtf.contains("\\cb"), "highlight should set a background color")
    }

    func testDisabledSyntaxOptionLeavesMarkupLiteral() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(
            from: "==mark==",
            syntaxOptions: MarkdownSyntaxOptions(highlight: false)
        ))
        let decoded = try XCTUnwrap(NSAttributedString(rtf: data, documentAttributes: nil))
        XCTAssertTrue(decoded.string.contains("==mark=="), "decoded: \(decoded.string)")
    }

    func testNestedEmphasisInsideStrong() throws {
        let rtf = try rtfString("**a _b_**")
        XCTAssertTrue(rtf.contains("\\b "), "expected outer bold")
        XCTAssertTrue(rtf.contains("\\i "), "expected nested italic")
    }
}

/// Round-4 export fixes: structural-only \pard indent injection and
/// ordered-list start numbers.
final class MarkdownRTFExporterRoundFourTests: XCTestCase {
    func testQuotedRTFSyntaxInABlockquoteIsNotInjectedWithIndentControlWords() throws {
        let source = "> the \\pard control word\n"
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: source))
        let rtf = String(decoding: data, as: UTF8.self)
        // The escaped literal (backslash backslash pard) must not gain
        // \li360 indent words mid-text.
        XCTAssertFalse(rtf.contains("\\\\pard\\li360"), "escaped \\pard stays literal text")
    }

    func testOrderedListStartNumberIsHonored() throws {
        let data = try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "5. five\n6. six\n"))
        let rtf = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(rtf.contains("5."), "the run starts at the literal 5: \(rtf.suffix(200))")
        XCTAssertFalse(rtf.contains("1."), "no renumber to 1")
    }

    func testHardLineBreakIsNotDoubledInParagraph() throws {
        // A hard line break (`  \n`) is a single break (the HTML export emits one
        // <br>); RTF emitted it twice — once via the inline span, once via the
        // paragraph join — yielding `\line \line` (a blank line).
        let rtf = String(decoding: try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "a  \nb")), as: UTF8.self)
        XCTAssertFalse(rtf.contains("\\line \\line"), "hard line break doubled: \(rtf)")
        XCTAssertEqual(
            rtf.components(separatedBy: "\\line").count - 1,
            1,
            "one hard break must emit exactly one \\line: \(rtf)"
        )
        // A soft break (no trailing spaces) still emits its single join \line.
        let soft = String(decoding: try XCTUnwrap(MarkdownRTFExporter.rtfData(from: "x\ny")), as: UTF8.self)
        XCTAssertEqual(soft.components(separatedBy: "\\line").count - 1, 1, soft)
    }
}

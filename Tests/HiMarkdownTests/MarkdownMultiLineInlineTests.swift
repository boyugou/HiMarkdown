import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Inline links, images, and inline math that wrap across a soft line break
/// within one paragraph or blockquote. The single-line scanners stop at the
/// first `\n`; `MarkdownParser.multiLineInlineSpans` recovers these by rerunning
/// them over a joined logical buffer (see `MarkdownParser+MultiLineInline.swift`).
final class MarkdownMultiLineInlineTests: XCTestCase {
    private func body(_ source: String) -> String {
        MarkdownHTMLExporter.htmlBody(from: source)
    }

    // MARK: - Links

    func testLinkWrappingInParagraphExports() {
        let html = body("[text that\nwraps](https://example.com)")
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">"), html)
        XCTAssertTrue(html.contains("text that") && html.contains("wraps"), html)
        XCTAssertFalse(html.contains("](https://example.com)"), "markup must not leak literally: \(html)")
    }

    func testLinkDestinationWrappingInParagraphExports() {
        let html = body("[label](\nhttps://example.com)")
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">"), html)
        XCTAssertTrue(html.contains(">label</a>"), html)
    }

    func testLinkWrappingInBlockquoteExports() {
        let html = body("> [text that\n> wraps](https://example.com)")
        XCTAssertTrue(html.contains("<blockquote>"), html)
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">"), html)
        XCTAssertFalse(html.contains("](https://example.com)"), html)
    }

    // MARK: - Images

    func testImageWrappingInParagraphExports() {
        let html = body("![alt\ntext](image.png)")
        XCTAssertTrue(html.contains("<img src=\"image.png\""), html)
        XCTAssertTrue(html.contains("alt=\"alt"), html)
        XCTAssertFalse(html.contains("](image.png)"), html)
    }

    func testImageWrappingInBlockquoteExports() {
        let html = body("> ![alt\n> text](image.png)")
        XCTAssertTrue(html.contains("<blockquote>"), html)
        XCTAssertTrue(html.contains("<img src=\"image.png\""), html)
        XCTAssertFalse(html.contains("](image.png)"), html)
    }

    // MARK: - Inline math

    func testInlineMathWrappingInParagraphExports() {
        let html = body("$a +\nb$")
        XCTAssertTrue(html.contains("class=\"math math-inline\""), html)
        XCTAssertFalse(html.contains("$a +"), "delimiters must be concealed: \(html)")
    }

    func testInlineMathWrappingInBlockquoteExports() {
        let html = body("> $a +\n> b$")
        XCTAssertTrue(html.contains("<blockquote>"), html)
        XCTAssertTrue(html.contains("class=\"math math-inline\""), html)
        XCTAssertFalse(html.contains("$a +"), html)
    }

    // MARK: - Block-boundary negatives

    func testLinkDoesNotJoinAcrossBlankLine() {
        let html = body("[text that\n\nwraps](https://example.com)")
        // A blank line ends the paragraph, so neither half forms a link.
        XCTAssertFalse(html.contains("<a href=\"https://example.com\">"), html)
        XCTAssertTrue(html.contains("](https://example.com)"), "the unmatched markup stays literal: \(html)")
    }

    func testMathDoesNotJoinAcrossBlankLine() {
        let html = body("$a +\n\nb$")
        XCTAssertFalse(html.contains("class=\"math math-inline\""), html)
    }

    func testLinkDoesNotJoinAcrossHeadingBlock() {
        let html = body("[text that\n# heading\nwraps](https://example.com)")
        XCTAssertFalse(html.contains("<a href=\"https://example.com\">"), html)
    }

    // MARK: - Single-line behavior unchanged

    func testSingleLineLinkStillExports() {
        let html = body("[here](https://example.com) and more")
        XCTAssertTrue(html.contains("<a href=\"https://example.com\">here</a>"), html)
    }

    func testSingleLineMathStillExports() {
        let html = body("inline $x + y$ math")
        XCTAssertTrue(html.contains("class=\"math math-inline\""), html)
    }

    func testPlainTwoLineParagraphUnaffected() {
        let html = body("first line\nsecond line")
        XCTAssertTrue(html.contains("<p>first line\nsecond line</p>"), html)
    }

    // MARK: - Parser spans (drives the editor styling path)

    func testParserEmitsMultiLineLinkSpanWithContiguousRange() {
        let source = "[text that\nwraps](https://example.com)"
        let parsed = MarkdownParser().parse(source)
        let linkSpan = parsed.spans.first { span in
            if case .link = span.kind { return true }
            return false
        }
        let span = try? XCTUnwrap(linkSpan)
        guard let span else { return }
        // sourceRange spans the whole construct including the interior newline.
        XCTAssertEqual(span.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        let nsSource = source as NSString
        XCTAssertEqual(nsSource.substring(with: span.openingMarkupRange), "[")
        XCTAssertTrue(nsSource.substring(with: span.contentRange).contains("\n"), "content covers the soft break")
    }

    func testEmptyAltImageWithWrappedDestinationKeepsItsInsertionPoint() throws {
        let source = "> ![](\r\n> photo.png)"
        let parsed = MarkdownParser().parse(source)
        let image = try XCTUnwrap(parsed.spans.first { span in
            if case .image("", "photo.png", _) = span.kind { return true }
            return false
        })
        let raw = source as NSString
        XCTAssertEqual(image.contentRange, NSRange(location: raw.range(of: "]").location, length: 0))
        XCTAssertEqual(raw.substring(with: image.sourceRange), "![](\r\n> photo.png)")
    }

    func testWrappedQuoteLabelCoversTheWholeSoftBreak() throws {
        let source = "> [\r\n> 城市👩🏽‍💻](target)\r\n> next"
        let parsed = MarkdownParser().parse(source)
        let link = try XCTUnwrap(parsed.spans.first { if case .link = $0.kind { return true }; return false })
        let raw = source as NSString
        XCTAssertEqual(raw.substring(with: link.openingMarkupRange), "[")
        XCTAssertEqual(raw.substring(with: link.contentRange), "\r\n> 城市👩🏽‍💻")
        XCTAssertEqual(raw.substring(with: link.closingMarkupRange), "](target)")
    }

    func testParserEmitsMultiLineMathSpan() {
        let parsed = MarkdownParser().parse("$a +\nb$")
        let hasMath = parsed.spans.contains { span in
            if case .inlineMath = span.kind { return true }
            return false
        }
        XCTAssertTrue(hasMath, "expected a multi-line inline-math span")
    }

    func testParserDoesNotEmitSpanAcrossBlankLine() {
        let parsed = MarkdownParser().parse("[text that\n\nwraps](https://example.com)")
        let hasLink = parsed.spans.contains { span in
            if case .link = span.kind { return true }
            return false
        }
        XCTAssertFalse(hasLink, "a blank line must break the join")
    }

    // MARK: - Editor renderer (source fidelity + styling)

    @MainActor
    func testRendererStylesWrappedLinkAndPreservesSource() {
        let renderer = MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, palette: ThemePalette(theme: .sepia))
        )
        let source = "[text that\nwraps](https://example.com)"
        let rendered = renderer.render(source, width: 600)
        // Source fidelity: the attributed string equals the raw source byte-for-byte.
        XCTAssertEqual(rendered.string, source)
        // The wrapped link text carries the link color across the soft break.
        let nsSource = source as NSString
        let wrapsLocation = nsSource.range(of: "wraps").location
        XCTAssertEqual(
            rendered.attribute(.foregroundColor, at: wrapsLocation, effectiveRange: nil) as? NSColor,
            ThemePalette(theme: .sepia).color(.link)
        )
    }

    // MARK: - Code spans

    func testParserEmitsMultiLineCodeSpan() {
        let source = "`foo\nbar`"
        let parsed = MarkdownParser().parse(source)
        let code = parsed.spans.first { if case .code = $0.kind { return true }; return false }
        XCTAssertNotNil(code, "a code span spanning a soft line break must be recognized")
        XCTAssertEqual(code?.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        XCTAssertFalse(
            parsed.spans.contains { if case .hardLineBreak = $0.kind { return true }; return false },
            "no hard break inside a code span"
        )
    }

    func testMultiLineCodeSpanExportsAsCode() {
        XCTAssertTrue(body("`foo\nbar`").contains("<code"), body("`foo\nbar`"))
        // Trailing spaces inside the span must not become a <br>.
        let html = body("`a  \nb`")
        XCTAssertTrue(html.contains("<code"), html)
        XCTAssertFalse(html.contains("<br>"), "no hard break inside a code span: \(html)")
    }
}

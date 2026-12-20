import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownExport
@testable import MarkdownRender

/// Emphasis (`strong`, `emphasis`, `strongEmphasis`, `strikethrough`) must pair
/// across a single soft line break within one paragraph or one blockquote, but
/// never across a blank line (paragraph break) or into a different block.
final class MarkdownMultiLineEmphasisTests: XCTestCase {
    // MARK: - HTML export

    func testInlineExportPairsWrappedBoldWithNativeLineEndings() {
        for lineBreak in ["\n", "\r\n", "\r", "\u{2028}", "\u{2029}"] {
            let source = "**first" + lineBreak + "second**"
            let html = MarkdownHTMLExporter.renderInlineMarkdown(source, syntaxOptions: .default)
            XCTAssertEqual(html, "<strong>first" + lineBreak + "second</strong>", lineBreak.debugDescription)
        }
    }

    func testParagraphBoldWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**bold that wraps\nonto the next line**")
        XCTAssertTrue(html.contains("<strong>bold that wraps\nonto the next line</strong>"), html)
    }

    func testParagraphItalicWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "*italic across\nlines*")
        XCTAssertTrue(html.contains("<em>italic across\nlines</em>"), html)
    }

    func testParagraphStrikethroughWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "~~struck across\nlines~~")
        XCTAssertTrue(html.contains("<del>struck across\nlines</del>"), html)
    }

    func testParagraphStrongEmphasisWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "***triple across\nlines***")
        XCTAssertTrue(html.contains("<em><strong>triple across\nlines</strong></em>"), html)
    }

    func testParagraphBoldWrapsAcrossThreeLines() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**a\nb\nc**")
        XCTAssertTrue(html.contains("<strong>a\nb\nc</strong>"), html)
    }

    func testBlockquoteBoldWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "> **a\n> b**")
        XCTAssertTrue(html.contains("<blockquote><p><strong>a\nb</strong></p></blockquote>"), html)
    }

    func testBlockquoteItalicWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "> *a\n> b*")
        XCTAssertTrue(html.contains("<em>a\nb</em>"), html)
    }

    func testBlockquoteStrikethroughWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "> ~~a\n> b~~")
        XCTAssertTrue(html.contains("<del>a\nb</del>"), html)
    }

    func testUnderscoreBoldWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "__bold across\nlines__")
        XCTAssertTrue(html.contains("<strong>bold across\nlines</strong>"), html)
    }

    func testPartialLineBoldWrapsAcrossLine() {
        let html = MarkdownHTMLExporter.htmlBody(from: "plain **bold\nwrap** tail")
        XCTAssertTrue(html.contains("<strong>bold\nwrap</strong>"), html)
        XCTAssertTrue(html.contains("plain "), html)
        XCTAssertTrue(html.contains(" tail"), html)
    }

    // MARK: - Negative cases (must not bold)

    func testBlankLineDoesNotJoinEmphasis() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**a\n\nb**")
        XCTAssertFalse(html.contains("<strong>"), html)
        XCTAssertTrue(html.contains("**a"), html)
        XCTAssertTrue(html.contains("b**"), html)
    }

    func testHeadingDoesNotJoinIntoFollowingParagraph() {
        // A `**` opened on a heading line must not pair with `**` on the next
        // paragraph line: they are different blocks.
        let html = MarkdownHTMLExporter.htmlBody(from: "# **a\n**b")
        XCTAssertFalse(html.contains("<strong>"), html)
    }

    func testSingleLineBoldUnchanged() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**bold**")
        XCTAssertTrue(html.contains("<p><strong>bold</strong></p>"), html)
    }

    func testSingleLineNestedEmphasisUnchanged() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**outer *inner* text**")
        XCTAssertTrue(html.contains("<strong>outer <em>inner</em> text</strong>"), html)
    }

    func testCrossLineNestedEmphasisInsideStrong() {
        let html = MarkdownHTMLExporter.htmlBody(from: "**outer *inner*\nmore**")
        XCTAssertTrue(html.contains("<strong>outer <em>inner</em>\nmore</strong>"), html)
    }

    // MARK: - Editor renderer

    private func font(_ s: NSAttributedString, at loc: Int) -> NSFont? {
        s.attribute(.font, at: loc, effectiveRange: nil) as? NSFont
    }

    private func isBold(_ s: NSAttributedString, at loc: Int) -> Bool {
        font(s, at: loc)?.fontDescriptor.symbolicTraits.contains(.bold) ?? false
    }

    private func isItalic(_ s: NSAttributedString, at loc: Int) -> Bool {
        font(s, at: loc)?.fontDescriptor.symbolicTraits.contains(.italic) ?? false
    }

    private func isStruck(_ s: NSAttributedString, at loc: Int) -> Bool {
        ((s.attribute(.strikethroughStyle, at: loc, effectiveRange: nil) as? Int) ?? 0) != 0
    }

    func testRendererBoldOnBothWrappedLines() {
        let source = "**bold that wraps\nonto the next line**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        XCTAssertEqual(rendered.string, source, "source fidelity")
        let ns = source as NSString
        XCTAssertTrue(isBold(rendered, at: ns.range(of: "bold").location))
        XCTAssertTrue(isBold(rendered, at: ns.range(of: "next").location))
    }

    func testRendererItalicAcrossLines() {
        let source = "*italic across\nlines*"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        XCTAssertTrue(isItalic(rendered, at: ns.range(of: "lines").location))
    }

    func testRendererStrikethroughAcrossLines() {
        let source = "~~struck across\nlines~~"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        XCTAssertTrue(isStruck(rendered, at: ns.range(of: "lines").location))
    }

    func testRendererStrongEmphasisAcrossLines() {
        let source = "***triple across\nlines***"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        let loc = ns.range(of: "lines").location
        XCTAssertTrue(isBold(rendered, at: loc))
        XCTAssertTrue(isItalic(rendered, at: loc))
    }

    func testRendererBlockquoteBoldAcrossLines() {
        let source = "> **a\n> b**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        XCTAssertTrue(isBold(rendered, at: ns.range(of: "a").location))
        XCTAssertTrue(isBold(rendered, at: ns.range(of: "b").location))
    }

    func testRendererDoesNotBoldAcrossBlankLine() {
        let source = "**a\n\nb**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        let ns = source as NSString
        XCTAssertFalse(isBold(rendered, at: ns.range(of: "a").location))
        XCTAssertFalse(isBold(rendered, at: ns.range(of: "b").location))
    }

    func testRendererSingleLineBoldUnchanged() {
        let source = "**bold**"
        let rendered = MarkdownAttributeRenderer().render(source, width: 800)
        XCTAssertTrue(isBold(rendered, at: (source as NSString).range(of: "bold").location))
    }

    // MARK: - Parser pass

    func testClosingBoldAtEndOfQuoteLineLeavesTheNextLineOutsideItsRange() throws {
        let source = "> **中\r\n> 文**\r\n> tail"
        let parser = MarkdownParser()
        let spans = parser.multiLineEmphasisSpans(source, blocks: parser.parse(source).blocks)
        let bold = try XCTUnwrap(spans.first { $0.kind == .strong })
        let raw = source as NSString
        XCTAssertEqual(raw.substring(with: bold.sourceRange), "**中\r\n> 文**")
        XCTAssertEqual(raw.substring(with: bold.closingMarkupRange), "**")
    }

    func testMultiLineSpanCarriesContiguousSourceRange() {
        let source = "**a\nb**"
        let parser = MarkdownParser()
        let doc = parser.parse(source)
        let spans = parser.multiLineEmphasisSpans(source, blocks: doc.blocks)
        XCTAssertEqual(spans.count, 1)
        let span = spans[0]
        XCTAssertEqual(span.kind, .strong)
        // Contiguous from the opening `**` to the closing `**`, covering the `\n`.
        XCTAssertEqual(span.sourceRange, NSRange(location: 0, length: (source as NSString).length))
        XCTAssertEqual((source as NSString).substring(with: span.openingMarkupRange), "**")
        XCTAssertEqual((source as NSString).substring(with: span.closingMarkupRange), "**")
    }

    func testSingleLineSourceProducesNoMultiLineSpans() {
        let source = "**bold** and *italic*"
        let parser = MarkdownParser()
        let doc = parser.parse(source)
        XCTAssertTrue(parser.multiLineEmphasisSpans(source, blocks: doc.blocks).isEmpty)
    }
}

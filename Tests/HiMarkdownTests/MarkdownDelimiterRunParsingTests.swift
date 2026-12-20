import MarkdownCore
import XCTest
@testable import MarkdownExport

final class MarkdownDelimiterRunParsingTests: XCTestCase {
    func testAdjacentStrongAndEmphasisHaveSeparateSourceRanges() {
        let source = "**bold***italic*"
        let spans = MarkdownParser().parse(source).spans
        XCTAssertEqual(spans.map(\.kind), [.strong, .emphasis])
        XCTAssertEqual(spans.map(\.sourceRange), [NSRange(location: 0, length: 8), NSRange(location: 8, length: 8)])
        XCTAssertEqual(spans.map(\.contentRange), [NSRange(location: 2, length: 4), NSRange(location: 9, length: 6)])
    }

    func testUnicodeFlankingKeepsUTF16SourceRanges() {
        let spans = MarkdownParser().parse("😀**粗体***𝛼*").spans
        XCTAssertEqual(spans.map(\.kind), [.strong, .emphasis])
        XCTAssertEqual(spans.map(\.sourceRange), [NSRange(location: 2, length: 6), NSRange(location: 8, length: 4)])
        XCTAssertEqual(spans.map(\.contentRange), [NSRange(location: 4, length: 2), NSRange(location: 9, length: 2)])
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "😀_word_😀"), "<p>😀<em>word</em>😀</p>")
    }

    func testManyUnmatchedRunsRemainLiteral() {
        let source = String(repeating: "*a ", count: 10_000) + String(repeating: "b_ ", count: 10_000)
        XCTAssertTrue(MarkdownParser().parseInlineSpans(source).isEmpty)
    }

    func testSharedRunsCanCloseOneSpanAndOpenTheNext() {
        for (source, expected) in [
            ("**bold***italic*", "<strong>bold</strong><em>italic</em>"),
            ("*italic***bold**", "<em>italic</em><strong>bold</strong>"),
            ("中文**粗体***斜体*", "中文<strong>粗体</strong><em>斜体</em>")
        ] {
            XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: source), "<p>\(expected)</p>", source)
        }
    }

    func testAmbiguousIntrawordRunsRespectTheRuleOfThree() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "**one****two**"), "<p><strong>one****two</strong></p>")
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "*one**two*"), "<p><em>one**two</em></p>")
    }

    func testDelimiterRolesRespectPunctuationWhitespaceAndEscapes() {
        for (source, expected) in [
            ("a*\"word\"*", "a*\"word\"*"),
            ("a**\"word\"**", "a**\"word\"**"),
            ("*\u{A0}word\u{A0}*", "*\u{A0}word\u{A0}*"),
            ("before_middle_after", "before_middle_after"),
            ("before*middle*after", "before<em>middle</em>after"),
            ("\\**word*", "*<em>word</em>")
        ] {
            let html = MarkdownHTMLExporter.htmlBody(from: source)
                .replacingOccurrences(of: "&quot;", with: "\"")
            XCTAssertEqual(html, "<p>\(expected)</p>", source)
        }
    }

    func testMixedMarkerNestingDoesNotCreateCrossingSpans() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "*one _two* three_"), "<p><em>one _two</em> three_</p>")
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "**outer *inner***"),
            "<p><strong>outer <em>inner</em></strong></p>"
        )
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "*outer **inner***"),
            "<p><em>outer <strong>inner</strong></em></p>"
        )
    }

    func testCombinedEmphasisExportsTheSpecifiedNestingOrder() {
        XCTAssertEqual(MarkdownHTMLExporter.htmlBody(from: "***both***"), "<p><em><strong>both</strong></em></p>")
        XCTAssertEqual(
            MarkdownHTMLExporter.htmlBody(from: "_____both_____"),
            "<p><em><strong><strong>both</strong></strong></em></p>"
        )
    }

    func testInlineCodeDelimitersCannotConsumeSurroundingEmphasis() {
        for source in ["*a `*`*", "_a `_`_"] {
            let marker = String(source.first!)
            XCTAssertEqual(
                MarkdownHTMLExporter.htmlBody(from: source),
                "<p><em>a <code spellcheck=\"false\">\(marker)</code></em></p>"
            )
            XCTAssertTrue(MarkdownParser().parse(source).spans.contains { $0.kind == .emphasis })
        }
    }

    func testInlineMathDelimitersCannotConsumeSurroundingEmphasis() {
        for source in ["*a $*$*", "_a $_$_", "**a $**$**"] {
            let parser = MarkdownParser()
            let document = parser.parse(source)
            let fullRange = NSRange(location: 0, length: source.utf16.count)
            XCTAssertTrue(document.spans.contains { $0.sourceRange == fullRange })
            XCTAssertTrue(
                parser.nestedEmphasisSpans(source, blocks: document.blocks)
                    .contains { $0.sourceRange == fullRange }
            )
        }
    }
}

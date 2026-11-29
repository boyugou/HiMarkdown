import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSyntaxOptionsTests: XCTestCase {
    func testDisabledInlineExtensionsAreNotParsed() {
        let parser = MarkdownParser(
            syntaxOptions: MarkdownSyntaxOptions(
                subscriptText: false,
                superscript: false,
                highlight: false,
                inlineMath: false,
                footnotes: false
            )
        )

        let document = parser.parse("H~2~O ^2^ ==mark== $x+1$ note[^1]")

        XCTAssertFalse(document.spans.contains { $0.kind == .subscriptText })
        XCTAssertFalse(document.spans.contains { $0.kind == .superscriptText })
        XCTAssertFalse(document.spans.contains { $0.kind == .highlight })
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
        XCTAssertFalse(document.spans.contains {
            if case .footnoteReference = $0.kind { return true }
            return false
        })
    }

    func testDisabledFootnotesAreNotParsedAsDefinitions() {
        let parser = MarkdownParser(syntaxOptions: MarkdownSyntaxOptions(footnotes: false))

        let document = parser.parse("[^1]: Hidden footnote\n\nBody")

        XCTAssertFalse(document.blocks.contains { $0.kind == .footnoteDefinition })
    }

    func testRendererUsesInjectedSyntaxOptions() {
        let renderer = MarkdownAttributeRenderer(
            syntaxOptions: MarkdownSyntaxOptions(highlight: false, inlineMath: false)
        )

        let document = renderer.parse("==mark== and $x$")

        XCTAssertFalse(document.spans.contains { $0.kind == .highlight })
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    private func latexParser() -> MarkdownParser {
        MarkdownParser(syntaxOptions: MarkdownSyntaxOptions(latexMathDelimiters: true))
    }

    func testLaTeXInlineMathDelimitersParseWhenEnabled() {
        let source = "value \\(x+1\\) end"
        let document = latexParser().parse(source)
        let math = document.spans.filter { $0.kind == .inlineMath }
        XCTAssertEqual(math.count, 1)
        XCTAssertEqual((source as NSString).substring(with: math[0].contentRange), "x+1")
    }

    func testLaTeXClosingDelimiterIgnoresEscapedBackslash() {
        // In `\(x\\)` the `\\` is a literal backslash, so the `)` is bare and
        // there is no valid `\)` closer — the span must not form (and must not
        // close one character early on the escaped backslash).
        let document = latexParser().parse("\\(x\\\\)")
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    func testLaTeXInlineMathDoesNotCrossCarriageReturn() {
        let document = latexParser().parse("\\(x\r\\)")
        XCTAssertFalse(document.spans.contains { $0.kind == .inlineMath })
    }

    @MainActor
    func testContainerReparsesWhenSyntaxOptionsChange() {
        let container = MarkdownTextViewContainer()
        container.updateText("==mark==")
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertTrue(container.lastRenderedDocument?.spans.contains { $0.kind == .highlight } == true)

        container.syntaxOptions = MarkdownSyntaxOptions(highlight: false)

        XCTAssertTrue(container.lastRenderedDocument?.spans.isEmpty == true)
    }
}

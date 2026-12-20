import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownSourceModeRenderingTests: XCTestCase {
    func testNonSourceModeRenderingMatchesExistingFirstCharacterAttributes() {
        let source = "# Heading\n**bold**"
        let renderer = MarkdownAttributeRenderer()

        let rendered = renderer.render(source, width: 800)
        // Position 2 lands inside "Heading" content (past the "# " markup).
        let font = rendered.attribute(.font, at: 2, effectiveRange: nil) as? NSFont

        // Regression: heading-1 content keeps the system bold heading font.
        XCTAssertEqual(font?.pointSize, 32)
        XCTAssertEqual(rendered.string, source)
    }

    func testSourceModeKeepsSourceFidelityAndMonospaceFamily() {
        let source = "# Heading\n**bold**\nplain"
        let renderer = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 16, lineHeightMultiple: 1.2)
        )

        let rendered = renderer.renderPlain(source, width: 800)
        // Source fidelity: every byte of the document is preserved verbatim.
        XCTAssertEqual(rendered.string, source)

        let nsSource = source as NSString
        let monospaceFamily = NSFont.monospacedSystemFont(ofSize: 16, weight: .regular).familyName

        // Source mode stays monospace at the body size everywhere; syntax tinting
        // only swaps in bold/italic variants of the same monospace family (the
        // size never changes), so the source reads as code, not proportional prose.
        for index in 0..<nsSource.length {
            let font = rendered.attribute(.font, at: index, effectiveRange: nil) as? NSFont
            XCTAssertEqual(font?.familyName, monospaceFamily, "char at \(index) should stay in the monospace family")
            XCTAssertEqual(font?.pointSize, 16, "char at \(index) should keep the body font size")
        }
    }

    func testSourceModeTintsHeadingAndInlineMarkupAwayFromPlainText() {
        let source = "# Heading\n\nplain paragraph\n\n**bold**"
        let renderer = MarkdownAttributeRenderer()

        let rendered = renderer.renderPlain(source, width: 800)
        let nsSource = source as NSString

        func color(at index: Int) -> NSColor? {
            rendered.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
        }

        let plainIndex = nsSource.range(of: "plain paragraph").location
        let plainColor = color(at: plainIndex)
        let headingMarkerColor = color(at: 0) // the leading '#'
        let boldMarkupColor = color(at: nsSource.range(of: "**bold**").location) // a '*'

        XCTAssertNotNil(plainColor)
        // Markup delimiters are dimmed away from plain body text, so the source is
        // structured rather than a flat wall of one color — and this holds even
        // under the System theme, where heading/text share the semantic label color.
        XCTAssertNotEqual(headingMarkerColor, plainColor, "the '#' marker should be dimmed")
        XCTAssertNotEqual(boldMarkupColor, plainColor, "emphasis '*' markup should be dimmed")

        // Heading text carries a bold weight even when its color matches body text.
        let headingTextFont = rendered.attribute(.font, at: 3, effectiveRange: nil) as? NSFont
        let plainFont = rendered.attribute(.font, at: plainIndex, effectiveRange: nil) as? NSFont
        let bold = NSFontDescriptor.SymbolicTraits.bold
        XCTAssertTrue(
            headingTextFont?.fontDescriptor.symbolicTraits.contains(bold) ?? false,
            "heading text should be bold"
        )
        XCTAssertFalse(plainFont?.fontDescriptor.symbolicTraits.contains(bold) ?? true, "plain text should not be bold")
    }

    func testSourceModeNumbersEveryLineAndReservesAGutter() {
        let source = "# Title\nsecond line\n\nfourth line"
        let renderer = MarkdownAttributeRenderer()
        let rendered = renderer.renderPlain(source, width: 800)
        let ns = source as NSString

        var numbers: [Int] = []
        rendered.enumerateAttribute(.hiMarkdownSourceLineNumbers, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, range, _ in
            guard let style = value as? MarkdownCodeLineNumberStyle else { return }
            // The number sits on the line's first character.
            let lineStart = ns.lineRange(for: NSRange(location: range.location, length: 0)).location
            if range.location == lineStart { numbers.append(style.lineNumber) }
            XCTAssertGreaterThan(style.gutterWidth, 0)
        }
        XCTAssertEqual(numbers, [1, 2, 3, 4], "every source line (including the blank one) is numbered in order")

        // The gutter is reserved as a head indent so the source text clears it.
        let paragraph = rendered.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        XCTAssertGreaterThan(paragraph?.firstLineHeadIndent ?? 0, 0)
        XCTAssertEqual(paragraph?.headIndent, paragraph?.firstLineHeadIndent)
    }

    func testSourceModeOutputDiffersFromWysiwygForMarkupHeavyInput() {
        let source = "# Heading\n**bold**"
        let renderer = MarkdownAttributeRenderer()

        let wysiwyg = renderer.render(source, width: 800)
        let plain = renderer.renderPlain(source, width: 800)

        // Same underlying text, different attributed representation.
        XCTAssertEqual(wysiwyg.string, plain.string)
        XCTAssertNotEqual(wysiwyg, plain)
    }
}

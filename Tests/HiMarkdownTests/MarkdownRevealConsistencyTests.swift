import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Inline-code delimiters and focus-mode/active-line paragraph ownership.
final class MarkdownRevealConsistencyTests: XCTestCase {
    private let renderer = MarkdownAttributeRenderer()

    // MARK: Inline code backticks share the content's monospace font when revealed

    func testRevealedInlineCodeBackticksUseCodeFont() {
        let source = "a `code` b"
        let ns = source as NSString
        let contentLocation = ns.range(of: "code").location
        let openingBacktick = contentLocation - 1
        // Caret inside the code content reveals the delimiters.
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: contentLocation + 1, length: 0)]
        )

        let backtickFont = rendered.attribute(.font, at: openingBacktick, effectiveRange: nil) as? NSFont
        let contentFont = rendered.attribute(.font, at: contentLocation, effectiveRange: nil) as? NSFont
        XCTAssertNotNil(backtickFont)
        XCTAssertEqual(
            backtickFont,
            contentFont,
            "a revealed backtick must match the monospace code font of its content"
        )
        XCTAssertTrue(backtickFont?.isFixedPitch ?? false, "the revealed backtick should be monospaced")
    }

    // MARK: Focus mode and active-line agree on paragraph ownership at boundaries

    func testCaretAtEndOfDocumentDoesNotDimItsParagraph() {
        let source = "Para 1\n\nPara 2"
        let length = (source as NSString).length
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: length, length: 0)],
            focusMode: true
        )

        let para2 = (source as NSString).range(of: "Para 2").location
        let color = rendered.attribute(.foregroundColor, at: para2, effectiveRange: nil) as? NSColor
        XCTAssertEqual(color, NSColor.labelColor, "a caret at end of document keeps its own paragraph undimmed")
    }

    func testSelectionEndingAtParagraphStartDoesNotUndimThatParagraph() {
        let source = "Para 1\n\nPara 2"
        let para2 = (source as NSString).range(of: "Para 2").location // selection ends exactly here
        let rendered = renderer.render(
            source,
            width: 800,
            activeRanges: [NSRange(location: 0, length: para2)],
            focusMode: true
        )

        let color = rendered.attribute(.foregroundColor, at: para2, effectiveRange: nil) as? NSColor
        XCTAssertEqual(
            color,
            ThemePalette(theme: .system).color(.secondaryText).withAlphaComponent(0.68),
            "a selection ending at a paragraph's start touches no character of it, so it stays dimmed"
        )
    }

    // MARK: Shared predicate contract

    func testParagraphPredicateHalfOpenForCaret() {
        let paragraph = NSRange(location: 8, length: 6) // [8, 14)
        // Caret at the upper bound belongs to the NEXT paragraph, not this one,
        // unless it is the end of the document.
        XCTAssertTrue(MarkupVisibilityPolicy.paragraphContainsActiveRange(
            [NSRange(location: 8, length: 0)],
            paragraph: paragraph,
            documentLength: 20
        ))
        XCTAssertFalse(MarkupVisibilityPolicy.paragraphContainsActiveRange(
            [NSRange(location: 14, length: 0)],
            paragraph: paragraph,
            documentLength: 20
        ))
        XCTAssertTrue(
            MarkupVisibilityPolicy.paragraphContainsActiveRange(
                [NSRange(location: 14, length: 0)],
                paragraph: paragraph,
                documentLength: 14
            ),
            "a caret at end of document belongs to the final paragraph"
        )
    }
}

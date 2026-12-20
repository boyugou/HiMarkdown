import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A concealed alert callout renders the list constructs written in its body:
/// a `> - item` line shows a bullet glyph (not the literal `-`), and a
/// `> - [ ] task` line shows a checkbox — reusing the quoted-construct helpers,
/// since a callout body is `> …` like a blockquote.
final class MarkdownAlertBodyConstructTests: XCTestCase {
    private func render(_ source: String) -> NSAttributedString {
        // Caret far from the alert so it is concealed (callout-styled).
        MarkdownAttributeRenderer().render(source, width: 700, activeRanges: [NSRange(location: 0, length: 0)])
    }

    func testAlertBodyBulletRendersAsGlyph() {
        let source = "Intro.\n\n> [!NOTE]\n> Body line.\n> - a bullet in the callout\n"
        let rendered = render(source)
        let bulletMarker = (source as NSString).range(of: "- a bullet")
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownBulletGlyph, at: bulletMarker.location, effectiveRange: nil),
            "a bullet in a callout body should render a bullet glyph"
        )
    }

    func testAlertBodyTaskRendersCheckbox() {
        let source = "Intro.\n\n> [!TIP]\n> Tasks:\n> - [ ] an open task in the callout\n"
        let rendered = render(source)
        let taskMarker = (source as NSString).range(of: "[ ]")
        XCTAssertNotNil(
            rendered.attribute(.hiMarkdownCheckboxGlyph, at: taskMarker.location, effectiveRange: nil),
            "a task item in a callout body should render a checkbox glyph"
        )
    }

    func testAlertBodyFencedCodeRendersAsPanel() {
        let source = "Intro.\n\n> [!IMPORTANT]\n> Embeds code:\n>\n> ```python\n> def inside():\n>     return 1\n> ```\n>\n> After.\n"
        let ns = source as NSString
        let caret = ns.range(of: "return").location + 1
        let rendered = MarkdownAttributeRenderer().render(
            source,
            width: 700,
            activeRanges: [NSRange(location: caret, length: 0)]
        )

        // The code content line sits in a code panel (not a ragged inline-code span).
        let codeLine = ns.range(of: "def inside")
        XCTAssertNotNil(
            rendered.attribute(
                .hiMarkdownCodeBlock,
                at: codeLine.location,
                effectiveRange: nil
            ) as? MarkdownCodeBlockBackground,
            "fenced code inside a callout should render as a code panel"
        )
        // The `>` marker on the code line is concealed (the inline-code span re-exposed it).
        let codeLineStart = ns.lineRange(for: codeLine).location
        let markerColor = rendered.attribute(.foregroundColor, at: codeLineStart, effectiveRange: nil) as? NSColor
        let markerFont = rendered.attribute(.font, at: codeLineStart, effectiveRange: nil) as? NSFont
        XCTAssertTrue(
            (markerColor?.alphaComponent ?? 1) == 0 || (markerFont?.pointSize ?? 99) < 1,
            "the `>` marker on a callout code line stays concealed"
        )
        // The opening fence is concealed (no literal ```python in the rendered view).
        let fence = ns.range(of: "```python")
        let fenceColor = rendered.attribute(.foregroundColor, at: fence.location, effectiveRange: nil) as? NSColor
        let fenceFont = rendered.attribute(.font, at: fence.location, effectiveRange: nil) as? NSFont
        XCTAssertTrue(
            (fenceColor?.alphaComponent ?? 1) == 0 || (fenceFont?.pointSize ?? 99) < 1,
            "the ```lang fence inside a callout is concealed"
        )
    }
}

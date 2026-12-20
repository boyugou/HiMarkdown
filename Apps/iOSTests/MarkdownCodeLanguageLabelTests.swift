import MarkdownCore
import MarkdownRender
import UIKit
import XCTest

/// The iOS code-block panel draws a language label ("SWIFT") in its bottom-right
/// chrome, matching the macOS editor. This pins the two halves the iOS draw
/// relies on: the renderer attaches the fence language to the code-block style,
/// and the shared `MarkdownCodeLanguageLabelLayout` (reachable from the iOS
/// module) places the label.
final class MarkdownCodeLanguageLabelTests: XCTestCase {
    private func codeBlockStyle(in source: String) -> MarkdownCodeBlockBackground? {
        let rendered = MarkdownAttributeRenderer().render(source, width: 360)
        var found: MarkdownCodeBlockBackground?
        rendered.enumerateAttribute(.hiMarkdownCodeBlock, in: NSRange(
            location: 0,
            length: rendered.length
        )) { value, _, stop in
            if let style = value as? MarkdownCodeBlockBackground, style.language != nil {
                found = style
                stop.pointee = true
            }
        }
        return found
    }

    func testFencedBlockCarriesItsLanguageOnTheStyle() throws {
        let style = try XCTUnwrap(codeBlockStyle(in: "```swift\nlet x = 1\n```\n"))
        XCTAssertEqual(
            style.language,
            "swift",
            "the fence info string rides on the code-block style for the panel to label"
        )
    }

    func testLabelTextUppercasesTheLanguage() {
        XCTAssertEqual(MarkdownCodeLanguageLabelLayout.labelText(for: "swift"), "SWIFT")
        XCTAssertEqual(MarkdownCodeLanguageLabelLayout.labelText(for: "Math"), "Math")
        XCTAssertNil(MarkdownCodeLanguageLabelLayout.labelText(for: nil))
        XCTAssertNil(MarkdownCodeLanguageLabelLayout.labelText(for: "   "))
    }

    func testLabelFrameSitsInThePanelBottomRightWhenItFits() throws {
        let panel = CGRect(x: 0, y: 0, width: 320, height: 80)
        let frame = try XCTUnwrap(MarkdownCodeLanguageLabelLayout.frame(for: "swift", in: panel, bodyFontSize: 17))
        XCTAssertGreaterThanOrEqual(frame.minX, panel.minX + MarkdownCodeLanguageLabelLayout.minimumLeadingClearance)
        XCTAssertEqual(frame.maxX, panel.maxX - MarkdownCodeLanguageLabelLayout.trailingInset, accuracy: 0.5)
        XCTAssertEqual(frame.maxY, panel.maxY - MarkdownCodeLanguageLabelLayout.bottomInset, accuracy: 0.5)
    }

    func testLabelIsDroppedWhenThePanelIsTooNarrow() {
        // A panel too narrow to seat the label without crowding the code returns
        // no frame, so the iOS draw skips it rather than overrunning the gutter.
        let narrow = CGRect(x: 0, y: 0, width: 80, height: 80)
        XCTAssertNil(MarkdownCodeLanguageLabelLayout.frame(for: "verylonglanguagename", in: narrow, bodyFontSize: 17))
    }
}

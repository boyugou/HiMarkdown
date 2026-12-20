import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownAlertConcealmentContainerTests: XCTestCase {
    func testEditingCalloutProseKeepsTheIconTasksAndFollowingLayout() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        host.window.setContentSize(NSSize(width: 375, height: 520))
        let source = """
        # Callout workflow

        > [!NOTE]
        > Check the kit.
        >
        > - [ ] Pack the map.
        > - [x] Charge the camera.

        After the callout.
        """
        let editor = host.container
        let view = editor.textView
        editor.layoutSubtreeIfNeeded()
        editor.updateText(source)
        let storage = try XCTUnwrap(view.textStorage)
        let manager = try XCTUnwrap(view.layoutManager)
        let textContainer = try XCTUnwrap(view.textContainer)

        func location(of text: String) -> Int { (view.string as NSString).range(of: text).location }
        func render(withCaretAt location: Int) {
            view.setSelectedRange(NSRange(location: location, length: 0))
            editor.applyMarkdownRendering(preservingSelection: true)
            manager.ensureLayout(for: textContainer)
        }
        func followingParagraphY() -> CGFloat {
            let glyph = manager.glyphIndexForCharacter(at: location(of: "After the callout."))
            return manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        func assertBodyRendered(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(
                storage.attribute(.foregroundColor, at: location(of: "> Check"), effectiveRange: nil) as? NSColor,
                .clear,
                file: file,
                line: line
            )
            for marker in ["[ ]", "[x]"] {
                XCTAssertNotNil(
                    storage.attribute(.hiMarkdownCheckboxGlyph, at: location(of: marker), effectiveRange: nil),
                    file: file,
                    line: line
                )
            }
        }
        func alertIcon() -> Any? {
            storage.attribute(.hiMarkdownInlineImageGlyph, at: location(of: "[!NOTE]"), effectiveRange: nil)
        }

        render(withCaretAt: location(of: "Callout workflow"))
        let outsideY = followingParagraphY()
        assertBodyRendered()
        XCTAssertNotNil(alertIcon())

        render(withCaretAt: location(of: "Check") + 2)
        assertBodyRendered()
        XCTAssertNotNil(alertIcon())
        XCTAssertEqual(followingParagraphY(), outsideY, accuracy: 0.5)

        render(withCaretAt: location(of: "NOTE") + 1)
        assertBodyRendered()
        XCTAssertNil(alertIcon(), "the alert marker must remain directly editable")
        XCTAssertNotEqual(
            storage.attribute(.foregroundColor, at: location(of: "[!NOTE]") + 1, effectiveRange: nil) as? NSColor,
            .clear
        )

        render(withCaretAt: location(of: "Charge") + 1)
        assertBodyRendered()
        XCTAssertNotNil(alertIcon())
        XCTAssertEqual(followingParagraphY(), outsideY, accuracy: 0.5)
        XCTAssertEqual(view.string, source)

        let kit = (source as NSString).range(of: "kit")
        view.insertText("bag", replacementRange: kit)
        editor.applyMarkdownRendering(preservingSelection: true)
        manager.ensureLayout(for: textContainer)
        let editedSource = (source as NSString).replacingCharacters(in: kit, with: "bag")
        XCTAssertEqual(view.string, editedSource)
        assertBodyRendered()
        XCTAssertNotNil(alertIcon())
        XCTAssertEqual(followingParagraphY(), outsideY, accuracy: 0.5)
    }
}

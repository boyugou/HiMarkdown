import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Verifies the `textVersion` counter is bumped on every character-edit path
/// the editor supports. This is the load-bearing invariant for the
/// version-counter-based cache validity check on the hot render path; a path
/// that mutates text without bumping the version would silently serve stale
/// cached data and crash the apply path with NSRangeException.
@MainActor
final class MarkdownTextStorageEditTrackerTests: XCTestCase {
    private func makeContainer() -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        return container
    }

    func testUpdateTextBumpsVersion() {
        let container = makeContainer()
        let before = container.textVersion
        container.updateText("hello")
        XCTAssertGreaterThan(container.textVersion, before)
    }

    func testSettingTextViewStringDirectlyBumpsVersion() {
        let container = makeContainer()
        container.updateText("initial")
        let before = container.textVersion
        container.textView.string = "replacement"
        XCTAssertGreaterThan(container.textVersion, before)
    }

    func testReplaceCharactersOnStorageBumpsVersion() {
        let container = makeContainer()
        container.updateText("hello")
        let before = container.textVersion
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: 5, length: 0), with: " world")
        XCTAssertGreaterThan(container.textVersion, before)
    }

    func testAttributeOnlyEditDoesNotBumpVersion() {
        let container = makeContainer()
        container.updateText("hello")
        // Wait out the post-updateText render so attribute-only edits below
        // are the only thing happening.
        container.applyMarkdownRendering(preservingSelection: true)
        let before = container.textVersion
        let range = NSRange(location: 0, length: 5)
        container.textView.textStorage?.addAttribute(.foregroundColor, value: NSColor.red, range: range)
        XCTAssertEqual(
            container.textVersion,
            before,
            "Pure-attribute edits must not invalidate the parse cache"
        )
    }

    func testOffMainCharacterEditDelegateHopsToMainInsteadOfTrapping() {
        let container = makeContainer()
        let tracker = MarkdownTextStorageEditTracker(container: container)
        let before = container.textVersion
        let bumped = expectation(description: "off-main edit version bump returned to main")

        DispatchQueue.global(qos: .userInitiated).async {
            tracker.textStorage(
                NSTextStorage(string: "x"),
                willProcessEditing: .editedCharacters,
                range: NSRange(location: 0, length: 1),
                changeInLength: 1
            )
            DispatchQueue.main.async {
                bumped.fulfill()
            }
        }

        wait(for: [bumped], timeout: 10)
        XCTAssertGreaterThan(container.textVersion, before)
    }

    func testCutUndoRedoCycleBumpsVersionAtEachStep() {
        let editor = MarkdownTextViewContainer()
        editor.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: editor.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = editor
        window.makeFirstResponder(editor.textView)

        let source = "A **strong** word"
        editor.updateText(source)
        let afterLoad = editor.textVersion

        editor.textView.setSelectedRange((source as NSString).range(of: "**strong**"))
        editor.textView.cut(nil)
        let afterCut = editor.textVersion
        XCTAssertGreaterThan(afterCut, afterLoad)

        editor.textView.undoManager?.undo()
        let afterUndo = editor.textVersion
        XCTAssertGreaterThan(afterUndo, afterCut)

        editor.textView.undoManager?.redo()
        let afterRedo = editor.textVersion
        XCTAssertGreaterThan(afterRedo, afterUndo)
    }
}

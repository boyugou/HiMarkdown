import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Regression: an empty-body task (`- [ ]` with nothing after, e.g. at the end
/// of the file) draws a checkbox and must also be toggleable. The click-toggle
/// parser previously required a trailing space, so the toggle was a silent
/// no-op while the checkbox looked clickable.
final class MarkdownEmptyTaskToggleTests: XCTestCase {
    func testEmptyTaskAtEndOfFileIsToggleable() {
        let source = "- [ ]"
        let checkboxLocation = (source as NSString).range(of: "[ ]").location
        let edit = MarkdownBlockEditor.taskListCompletionEdit(text: source, characterLocation: checkboxLocation)
        XCTAssertNotNil(edit, "empty-body task at EOF should produce a toggle edit")
    }

    func testEmptyCheckedTaskTogglesBack() {
        let source = "- [x]"
        let checkboxLocation = (source as NSString).range(of: "[x]").location
        let edit = MarkdownBlockEditor.taskListCompletionEdit(text: source, characterLocation: checkboxLocation)
        XCTAssertNotNil(edit)
    }

    func testTaskWithBodyStillToggleable() {
        let source = "- [ ] do it"
        let loc = (source as NSString).range(of: "[ ]").location
        XCTAssertNotNil(MarkdownBlockEditor.taskListCompletionEdit(text: source, characterLocation: loc))
    }
}

/// The VoiceOver custom action on the editor toggles the caret line's task
/// through the same calculator as a checkbox click.
@MainActor
final class MarkdownAccessibilityTaskToggleTests: XCTestCase {
    func testCustomActionTogglesTheCaretLineTask() throws {
        let container = MarkdownTextViewContainer()
        container.updateText("- [ ] task\n")
        container.textView.setSelectedRange(NSRange(location: 7, length: 0))

        let actions = try XCTUnwrap(container.textView.accessibilityCustomActions())
        XCTAssertEqual(actions.count, 1)
        XCTAssertEqual(actions[0].handler?(), true)
        XCTAssertEqual(container.textView.string, "- [x] task\n")
    }
}


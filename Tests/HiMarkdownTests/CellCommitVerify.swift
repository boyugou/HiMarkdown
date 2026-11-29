import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Typing into the in-place cell editor and then navigating (Tab / arrow) must
/// commit the typed text — i.e. the field's value is read live, not from a stale
/// pre-edit snapshot.
@MainActor
final class MarkdownTableCellCommitTests: XCTestCase {
    func testTypedTextCommitsOnTabNavigation() throws {
        let table = "| Name | Score |\n|:-----|------:|\n| Alpha | 10 |\n| Beta | 200 |"
        let source = "Intro.\n\n\(table)\n\nAfter."
        let editor = makeMarkdownTextViewFocusedEditor()
        let tv = editor.container.textView
        tv.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        tv.textContainer?.size = NSSize(width: 860, height: 1_000_000)
        editor.container.updateText(source)
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        editor.container.applyMarkdownRendering(preservingSelection: true)
        try XCTUnwrap(tv.layoutManager).ensureLayout(for: try XCTUnwrap(tv.textContainer))

        let carrier = (tv.string as NSString).range(of: "| Name").location
        let ctx = try XCTUnwrap(tv.makeTableCellContext(carrierLocation: carrier, displayRow: 1, displayColumn: 0))
        let field = MarkdownTableCellField(frame: ctx.cellFrame)
        field.configure(host: tv, context: ctx)
        tv.addSubview(field)
        editor.window.makeFirstResponder(field)

        let fieldEditor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        fieldEditor.selectedRange = NSRange(location: 0, length: (field.stringValue as NSString).length)
        fieldEditor.insertText("Player", replacementRange: fieldEditor.selectedRange)

        tv.navigateTableCellEditor(.forward)
        XCTAssertTrue(tv.string.contains("Player"), "typed text must be committed on Tab navigation")
        XCTAssertFalse(tv.string.contains("| Alpha |"), "the old cell text is replaced")
    }
}

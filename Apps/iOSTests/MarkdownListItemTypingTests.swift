import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Code and headings that start directly behind a list marker, edited through the calls that a
/// keyboard makes. A `^` stands for the caret.
@MainActor
final class MarkdownListItemTypingTests: XCTestCase {
    func testTypingKeepsCodeInItsItem() {
        for (before, text, after) in [
            ("- ```\n  a\n^\n  ```", "x", "- ```\n  a\n  x^\n  ```"),
            ("- ```\n  a^\n  ```", "\n", "- ```\n  a\n  ^\n  ```"),
            ("1. ```\n   a\n   ^\n   ```\n2. b", "\n", "1. ```\n   a\n   \n   ```\n2. ^\n3. b"),
            ("- # Title^", "\n", "- # Title\n- ^"),
            ("1. ~~~\n   ~~^\n   ~~~\n2. next", "~", "1. ~~~\n   ~~~\n2. ^\n3. next"),
        ] {
            check(before, after) { send(text, replacing: $0.textView.selectedRange, to: $0) }
        }
    }

    func testDeletingKeepsTheItem() {
        for (before, after) in [
            ("- ```\n  a\n  ^b\n  ```", "- ```\n  a^b\n  ```"),
            ("- # ^Title", "- ^Title"),
            ("> ## ^Title", "> ^Title"),
        ] {
            check(before, after) { controller in
                let caret = controller.textView.selectedRange.location
                send("", replacing: NSRange(location: caret - 1, length: 1), to: controller)
            }
        }
    }

    func testAnInputMethodComposesInsideTheCode() {
        check("- ```\n^\n  ```", "- ```\n  \u{4F60}^\n  ```") { controller in
            controller.textView.setMarkedText("ni", selectedRange: NSRange(location: 2, length: 0))
            controller.textView.insertText("\u{4F60}")
        }
    }

    private func check(
        _ before: String, _ after: String, line: UInt = #line, _ edit: (MarkdownEditorController) -> Void
    ) {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        let source = before.replacingOccurrences(of: "^", with: "")
        controller.source = source
        controller.textView.selectedRange = NSRange(location: (before as NSString).range(of: "^").location, length: 0)
        controller.applyRendering(preservingSelection: true)
        edit(controller)
        let result = NSMutableString(string: controller.source)
        result.insert("^", at: controller.textView.selectedRange.location)
        XCTAssertEqual(result as String, after, line: line)
    }

    private func send(_ text: String, replacing range: NSRange, to controller: MarkdownEditorController) {
        let view = controller.textView
        guard controller.textView(view, shouldChangeTextIn: range, replacementText: text) else { return }
        if text.isEmpty { view.deleteBackward() } else { view.insertText(text) }
    }
}

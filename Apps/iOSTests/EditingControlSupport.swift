import UIKit
import XCTest
@testable import HiMarkdowniOS

/// The controls around the keyboard, wherever the device shows them: in the bar
/// above it on iPhone and in the shortcut bar on iPad.
@MainActor
enum EditingControlSupport {
    static func press(
        _ id: String, for view: UITextView, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        if let button = buttons(in: view.inputAccessoryView).first(where: { $0.accessibilityIdentifier == id }) {
            XCTAssertTrue(button.isEnabled, "\(id) is dimmed", file: file, line: line)
            button.sendActions(for: .primaryActionTriggered)
            return
        }
        let assistant = view.inputAssistantItem
        let items = (assistant.leadingBarButtonGroups + assistant.trailingBarButtonGroups).flatMap(\.barButtonItems)
        let item = try XCTUnwrap(items.first { $0.accessibilityIdentifier == id }, "no \(id)", file: file, line: line)
        XCTAssertTrue(item.isEnabled, "\(id) is dimmed", file: file, line: line)
        UIButton(primaryAction: try XCTUnwrap(item.primaryAction)).sendActions(for: .primaryActionTriggered)
    }

    static func buttons(in view: UIView?) -> [UIButton] {
        guard let view else { return [] }
        return (view as? UIButton).map { [$0] } ?? view.subviews.flatMap(buttons)
    }

    static func editor(_ source: String, caretBefore text: String? = nil) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        var caret = source.utf16.count
        if let text {
            caret = (source as NSString).range(of: text).location
            XCTAssertNotEqual(caret, NSNotFound, "\(text) is not in the text")
        }
        controller.textView.selectedRange = NSRange(location: caret, length: 0)
        return controller
    }
}

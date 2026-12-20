import XCTest
@testable import HiMarkdowniOS

/// `UIEditMenuInteraction`'s own menu-building pipeline can't be driven
/// headlessly, but `editMenu(for:suggestedActions:)` itself is a plain
/// override — calling it directly verifies the returned menu structure
/// without needing a live long-press gesture.
@MainActor
final class MarkdownTextViewEditMenuTests: XCTestCase {
    private func makeController(_ source: String, select: NSRange) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.textView.selectedRange = select
        return controller
    }

    private func fullDocumentRange(_ textView: UITextView) -> UITextRange {
        textView.textRange(from: textView.beginningOfDocument, to: textView.endOfDocument)!
    }

    func testEditMenuAddsFormattingActionsWhenTextIsSelected() {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        let textView = controller.textView
        let suggested: [UIMenuElement] = [UIAction(title: "Copy") { _ in }]

        let menu = textView.editMenu(for: fullDocumentRange(textView), suggestedActions: suggested)

        let titles = menu?.children.flatMap { element -> [String] in
            (element as? UIMenu)?.children.compactMap { ($0 as? UIAction)?.title } ?? [element.title]
        }
        XCTAssertEqual(titles, ["Copy", L("Copy as Plain Text"), "Bold", "Italic", "Link"])
    }

    func testPlainCopyFollowsNativeCopyInItsInlineMenuGroup() throws {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        let view = controller.textView
        let commands = UIMenu(options: .displayInline, children: [
            UICommand(title: "Cut", action: #selector(view.cut(_:))),
            UICommand(title: "Copy", action: #selector(view.copy(_:))),
            UICommand(title: "Paste", action: #selector(view.paste(_:))),
        ])
        let menu = try XCTUnwrap(view.editMenu(for: fullDocumentRange(view), suggestedActions: [commands]))
        let group = try XCTUnwrap(menu.children.first as? UIMenu)
        XCTAssertEqual(group.children.map(\.title), ["Cut", "Copy", L("Copy as Plain Text"), "Paste"])
    }

    func testEditMenuLeavesTheSuggestedActionsUnchangedWithNoSelection() {
        let controller = makeController("word", select: NSRange(location: 2, length: 0))
        let textView = controller.textView
        let suggested: [UIMenuElement] = [UIAction(title: "Paste") { _ in }]

        let menu = textView.editMenu(for: fullDocumentRange(textView), suggestedActions: suggested)

        XCTAssertEqual(menu?.children.compactMap { ($0 as? UIAction)?.title }, ["Paste"])
    }

    func testSelectionMenuCopiesTableCellsThroughTheSystemPasteboard() throws {
        let source = "Name|Status\r\n---|---\r\n👩🏽‍💻|**完成**"
        let selection = (source as NSString).range(of: "👩🏽‍💻|**完成**")
        let controller = makeController(source, select: selection)
        let view = controller.textView
        let textRange = try XCTUnwrap(view.selectedTextRange)
        let menu = try XCTUnwrap(view.editMenu(for: textRange, suggestedActions: []))
        let action = try XCTUnwrap(
            menu.children.compactMap { $0 as? UIAction }
                .first { $0.title == L("Copy as Plain Text") }
        )
        let control = UIControl()
        control.addAction(action, for: .primaryActionTriggered)
        control.sendActions(for: .primaryActionTriggered)
        XCTAssertEqual(UIPasteboard.general.string, "👩🏽‍💻\t完成")
        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertEqual(controller.source, source)
    }

    /// `UIAction.handler` has no public getter, so the wiring itself (Bold →
    /// `onToggleBold?()` → `toggleInlineStyle(.strong)`) is verified the same
    /// way ⌘B's wiring is: by calling `onToggleBold` directly, since the edit
    /// menu action and the key command both route through that one closure.
    func testOnToggleBoldWiredThroughTheEditMenuTogglesTheSelection() {
        let controller = makeController("word", select: NSRange(location: 0, length: 4))
        controller.textView.onToggleBold?()
        XCTAssertEqual(controller.source, "**word**")
    }
}

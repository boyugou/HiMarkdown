import UIKit
import XCTest
@testable import HiMarkdowniOS

/// The iPad's shortcut bar, which these tests can read on every device.
@MainActor
final class ShortcutBarTests: XCTestCase {
    /// The document in a window, because a cell takes over the keyboard focus.
    private func editor(_ source: String) -> MarkdownEditorController {
        let controller = EditingControlSupport.editor(source)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 756, height: 1158))
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(controller.textView)
        window.makeKeyAndVisible()
        controller.textView.becomeFirstResponder()
        addTeardownBlock { @MainActor in
            controller.cancelActiveCellEditor()
            window.isHidden = true
        }
        return controller
    }

    private func bar(of view: UITextView) -> [[UIBarButtonItemGroup]] {
        [view.inputAssistantItem.leadingBarButtonGroups, view.inputAssistantItem.trailingBarButtonGroups]
    }

    private func item(_ id: String, in groups: [[UIBarButtonItemGroup]]) throws -> UIBarButtonItem {
        try XCTUnwrap(groups.joined().flatMap(\.barButtonItems).first { $0.accessibilityIdentifier == id }, id)
    }

    /// The titles of a menu, with those of the menus in it.
    private func titles(_ menu: UIMenu?) -> [String] {
        (menu?.children ?? []).flatMap { ($0 as? UIMenu).map { [$0.title] + titles($0) } ?? [$0.title] }
    }

    /// Beside the word suggestions, a small iPad has 150 points on each side: three controls.
    func testEachSideFitsBesideTheSuggestionsOfASmallIPad() throws {
        let editor = editor("| Tree | Height |\n| --- | --- |\n| Oak | 20 |")
        let controls = EditingControls(controller: editor, idiom: .pad)
        editor.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        let field = try XCTUnwrap(editor.activeCellField)
        let cell = TableCellControls(field: field, idiom: .pad)
        cell.install()
        for groups in [bar(of: editor.textView), bar(of: field)].joined() {
            XCTAssertFalse(groups.isEmpty)
            let narrow = groups.map { $0.representativeItem == nil ? $0.barButtonItems.count : 1 }
            XCTAssertLessThanOrEqual(narrow.reduce(0, +), 3)
        }
        withExtendedLifetime((controls, cell)) {}
    }

    func testAGroupInOneControlLeavesNothingOut() throws {
        let editor = editor("- item")
        let controls = EditingControls(controller: editor, idiom: .pad)
        controls.refresh()
        for group in bar(of: editor.textView).joined() {
            guard let summary = group.representativeItem else { continue }
            let offered = titles(summary.menu)
            for item in group.barButtonItems where item.primaryAction != nil {
                XCTAssertTrue(offered.contains(item.accessibilityLabel ?? ""), item.accessibilityLabel ?? "")
            }
            for item in group.barButtonItems where item.primaryAction == nil {
                XCTAssertTrue(Set(titles(item.menu)).isSubset(of: offered), item.accessibilityLabel ?? "")
            }
        }
        withExtendedLifetime(controls) {}
    }

    /// The system's own Undo stayed dimmed after the editor had continued the list.
    func testUndoFollowsAChangeThatTheEditorMade() throws {
        let editor = editor("- first")
        let controls = EditingControls(controller: editor, idiom: .pad)
        controls.refresh()
        XCTAssertFalse(try item("editor.undo", in: bar(of: editor.textView)).isEnabled)
        editor.perform(.taskList)
        controls.refresh()
        XCTAssertTrue(try item("editor.undo", in: bar(of: editor.textView)).isEnabled)
        withExtendedLifetime(controls) {}
    }
}

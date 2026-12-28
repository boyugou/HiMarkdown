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

    private func ids(_ groups: [[UIBarButtonItemGroup]]) -> [String] {
        groups.joined().flatMap(\.barButtonItems).compactMap(\.accessibilityIdentifier)
    }

    /// Beside the word suggestions, a small iPad has 150 points on each side: three controls.
    func testEachSideFitsBesideTheSuggestionsOfASmallIPad() throws {
        let editor = editor("| Tree | Height |\n| --- | --- |\n| Oak | 20 |")
        let keyboard = OnScreenKeyboard()
        let controls = EditingControls(controller: editor, idiom: .pad, keyboard: keyboard)
        editor.reopenCellEditor(carrierLocation: 0, displayRow: 1, displayColumn: 0)
        let field = try XCTUnwrap(editor.activeCellField)
        let cell = TableCellControls(field: field, idiom: .pad, keyboard: keyboard)
        cell.install()
        for groups in [bar(of: editor.textView), bar(of: field)].joined() {
            XCTAssertFalse(groups.isEmpty)
            XCTAssertLessThanOrEqual(groups.map(\.barButtonItems.count).reduce(0, +), 3)
            XCTAssertTrue(groups.allSatisfy { $0.representativeItem == nil }, "UIKit squeezes such a group")
        }
        XCTAssertFalse(ids(bar(of: field)).contains("table-cell.previous"))
        keyboard.showsKeys = false
        XCTAssertTrue(ids(bar(of: field)).contains("table-cell.previous"))
        XCTAssertTrue(ids(bar(of: editor.textView)).contains("editor.bold"))
        keyboard.showsKeys = true
        XCTAssertFalse(ids(bar(of: editor.textView)).contains("editor.bold"))
        withExtendedLifetime((controls, cell)) {}
    }

    func testTheShortBarLeavesNothingOut() throws {
        let editor = editor("- item")
        let keyboard = OnScreenKeyboard()
        let controls = EditingControls(controller: editor, idiom: .pad, keyboard: keyboard)
        controls.refresh()
        func offered() -> Set<String> {
            Set(bar(of: editor.textView).joined().flatMap(\.barButtonItems).flatMap { item in
                titles(item.menu) + (item.primaryAction == nil ? [] : [item.accessibilityLabel ?? ""])
            })
        }
        let short = offered()
        keyboard.showsKeys = false
        XCTAssertTrue(short.contains(EditingAction.bold.title))
        XCTAssertEqual(offered().subtracting(short), [])
        withExtendedLifetime(controls) {}
    }

    /// Changing one control once drew every control of its group in one place.
    func testAControlOfTheLongBarFollowsTheText() throws {
        let editor = editor("plain")
        let keyboard = OnScreenKeyboard()
        keyboard.showsKeys = false
        let controls = EditingControls(controller: editor, idiom: .pad, keyboard: keyboard)
        editor.textView.selectedRange = NSRange(location: 0, length: 5)
        controls.refresh()
        XCTAssertFalse(try item("editor.bold", in: bar(of: editor.textView)).isSelected)
        editor.perform(.bold)
        controls.refresh()
        let bold = try item("editor.bold", in: bar(of: editor.textView))
        XCTAssertTrue(bold.isSelected)
        // Each of these is a new object that chooses its color when it is drawn.
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            XCTAssertEqual(
                bold.tintColor?.resolvedColor(with: traits), MarkdownAccent.currentColor.resolvedColor(with: traits)
            )
        }
        withExtendedLifetime(controls) {}
    }

    func testABarWithoutKeysIsAHardwareKeyboard() {
        let screen = CGRect(x: 0, y: 0, width: 744, height: 1133)
        func shows(_ y: CGFloat, _ height: CGFloat) -> Bool? {
            OnScreenKeyboard.showsKeys(frame: CGRect(x: 0, y: y, width: 744, height: height), screen: screen)
        }
        XCTAssertEqual(shows(796, 337), true)
        XCTAssertEqual(shows(1078, 55), false)
        XCTAssertEqual(shows(1078, 337), false, "the keys are below the screen")
        XCTAssertNil(OnScreenKeyboard.showsKeys(frame: .zero, screen: screen))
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

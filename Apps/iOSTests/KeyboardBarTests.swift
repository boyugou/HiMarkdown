import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class KeyboardBarTests: XCTestCase {
    private func bar(_ source: String, caretBefore text: String?, width: CGFloat) -> (KeyboardBar, EditingControls) {
        let editor = EditingControlSupport.editor(source, caretBefore: text)
        let controls = EditingControls(controller: editor, idiom: .phone)
        controls.refresh()
        let bar = controls.bar
        bar.frame = CGRect(x: 0, y: 0, width: width, height: KeyboardBar.height)
        bar.layoutIfNeeded()
        addTeardownBlock { @MainActor in _ = editor }
        return (bar, controls)
    }

    private func ids(_ bar: KeyboardBar) -> [String] {
        EditingControlSupport.buttons(in: bar).map { $0.accessibilityIdentifier ?? "" }
    }

    /// The narrowest supported iPhone is 375 points wide.
    func testEveryControlIsVisibleAndLargeEnough() {
        for (source, text) in [("Some words", "words"), ("- item", "item")] {
            for width in [375.0, 440, 667, 956] {
                let (bar, controls) = bar(source, caretBefore: text, width: width)
                let buttons = EditingControlSupport.buttons(in: bar)
                XCTAssertGreaterThanOrEqual(buttons.count, 8)
                for button in buttons {
                    let frame = button.convert(button.bounds, to: bar)
                    let name = "\(button.accessibilityIdentifier ?? "") at \(width)"
                    XCTAssertGreaterThanOrEqual(frame.width, 44, name)
                    XCTAssertGreaterThanOrEqual(frame.height, 44, name)
                    XCTAssertTrue(bar.bounds.contains(frame), name)
                    XCTAssertFalse(button.accessibilityLabel?.isEmpty ?? true, name)
                    XCTAssertNotNil(button.configuration?.image, name)
                }
                withExtendedLifetime(controls) {}
            }
        }
    }

    func testAListBringsItsLevelsInPlaceOfWordStyles() {
        let (prose, first) = bar("Some words", caretBefore: "words", width: 375)
        XCTAssertTrue(ids(prose).contains("editor.taskList"))
        XCTAssertFalse(ids(prose).contains("editor.indent"))
        let (list, second) = bar("- one\n- two", caretBefore: "two", width: 375)
        XCTAssertTrue(ids(list).contains("editor.indent"))
        XCTAssertTrue(ids(list).contains("editor.outdent"))
        XCTAssertEqual(ids(list).last, "editor.hideKeyboard")
        withExtendedLifetime((first, second)) {}
    }

    func testTheStyleButtonSaysWhatTheLineIs() {
        let (bar, controls) = bar("## Trail", caretBefore: "Trail", width: 375)
        let style = EditingControlSupport.buttons(in: bar).first { $0.accessibilityIdentifier == "editor.styles" }
        XCTAssertEqual(style?.accessibilityValue, EditingAction.heading(2).title)
        XCTAssertEqual(style?.isSelected, true)
        withExtendedLifetime(controls) {}
    }
}

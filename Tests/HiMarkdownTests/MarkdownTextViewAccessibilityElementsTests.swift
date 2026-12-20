import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Each task-list checkbox becomes its own `.checkBox`-role accessibility
/// element (Voice Control / Switch Control tap target), additive to whatever
/// `NSTextView` reports on its own.
@MainActor
final class MarkdownTextViewAccessibilityElementsTests: XCTestCase {
    private func renderedContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        container.layoutSubtreeIfNeeded()
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        container.layoutSubtreeIfNeeded()
        return container
    }

    func testUncheckedTaskExposesACheckboxElement() throws {
        let container = renderedContainer("- [ ] buy milk\n")

        let children = try XCTUnwrap(container.textView.accessibilityChildren())
        let checkbox = try XCTUnwrap(children.first as? NSAccessibilityElement)

        XCTAssertEqual(checkbox.accessibilityRole(), .checkBox)
        XCTAssertEqual(checkbox.accessibilityValue() as? NSNumber, NSNumber(value: false))
    }

    func testCheckedTaskReportsCheckedValue() throws {
        let container = renderedContainer("- [x] done already\n")

        let children = try XCTUnwrap(container.textView.accessibilityChildren())
        let checkbox = try XCTUnwrap(children.first as? NSAccessibilityElement)

        XCTAssertEqual(checkbox.accessibilityValue() as? NSNumber, NSNumber(value: true))
    }

    func testPressingTheElementTogglesTheSourceTask() throws {
        let container = renderedContainer("- [ ] buy milk\n")

        let children = try XCTUnwrap(container.textView.accessibilityChildren())
        let checkbox = try XCTUnwrap(children.first as? NSAccessibilityElement)

        XCTAssertTrue(checkbox.accessibilityPerformPress())
        XCTAssertEqual(container.textView.string, "- [x] buy milk\n")
    }

    func testMultipleTasksEachGetTheirOwnElement() throws {
        let container = renderedContainer("- [ ] first\n- [x] second\n- [ ] third\n")

        let children = try XCTUnwrap(container.textView.accessibilityChildren())
        let checkboxes = children.compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .checkBox }

        XCTAssertEqual(checkboxes.count, 3)
    }

    func testPlainTextExposesNoCheckboxElements() throws {
        let container = renderedContainer("just a paragraph, no tasks here\n")

        let children = container.textView.accessibilityChildren() ?? []
        let checkboxes = children.compactMap { $0 as? NSAccessibilityElement }
            .filter { $0.accessibilityRole() == .checkBox }

        XCTAssertTrue(checkboxes.isEmpty)
    }
}

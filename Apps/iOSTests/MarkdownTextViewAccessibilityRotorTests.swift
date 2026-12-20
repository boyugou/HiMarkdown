import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownTextViewAccessibilityRotorTests: XCTestCase {
    func testHeadingAndLinkRotorsAreWired() {
        let controller = MarkdownEditorController()

        let rotors = controller.textView.accessibilityCustomRotors

        // A heading rotor and a link rotor, both appended (UITextView supplies
        // no custom rotors of its own).
        XCTAssertEqual(rotors?.count, 2)
        XCTAssertTrue(rotors?.contains { $0.systemRotorType == .heading } ?? false)
        XCTAssertTrue(rotors?.contains { $0.systemRotorType == .link } ?? false)
    }

    func testRotorSearchUsesRenderedHeadingsAndMovesBackwardPastLinkLabels() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        controller.source = """
        # 开头 📝

        [First](https://example.com/1) and **[Second](https://example.com/2)**.

        A wrapped
        heading
        =======

        ```
        # hidden
        ```
        """
        let original = controller.source
        let predicate = UIAccessibilityCustomRotorSearchPredicate()
        func search(
            _ type: UIAccessibilityCustomRotor.SystemRotorType,
            _ direction: UIAccessibilityCustomRotor.Direction,
            from item: UIAccessibilityCustomRotorItemResult
        ) throws -> UIAccessibilityCustomRotorItemResult? {
            predicate.currentItem = item
            predicate.searchDirection = direction
            let rotor = try XCTUnwrap(view.accessibilityCustomRotors?.first { $0.systemRotorType == type })
            return rotor.itemSearchBlock(predicate)
        }
        func textOf(_ item: UIAccessibilityCustomRotorItemResult) throws -> String {
            try XCTUnwrap(view.text(in: XCTUnwrap(item.targetRange)))
        }
        let start = UIAccessibilityCustomRotorItemResult(targetElement: view, targetRange: nil)
        view.selectedRange = NSRange(location: 0, length: 0)
        let first = try XCTUnwrap(search(.heading, .next, from: start))
        XCTAssertEqual(try textOf(first), "开头 📝")
        let second = try XCTUnwrap(search(.heading, .next, from: first))
        XCTAssertEqual(try textOf(second), "A wrapped\nheading")
        XCTAssertNil(try search(.heading, .next, from: second))
        let secondLink = try XCTUnwrap(search(.link, .previous, from: second))
        XCTAssertEqual(try textOf(secondLink), "Second")
        let firstLink = try XCTUnwrap(search(.link, .previous, from: secondLink))
        XCTAssertEqual(try textOf(firstLink), "First")
        XCTAssertNil(try search(.link, .previous, from: firstLink))
        let again = try XCTUnwrap(search(.link, .next, from: firstLink))
        XCTAssertEqual(try textOf(again), "Second")
        XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: 0))
        XCTAssertEqual(controller.source, original)
    }

    func testEnteringTheRotorFromOutsideTheEditorStartsAtTheDocumentBoundary() throws {
        let controller = MarkdownEditorController()
        controller.source = "# First\n\n# 最后"
        let view = controller.textView
        let rotor = try XCTUnwrap(view.accessibilityCustomRotors?.first { $0.systemRotorType == .heading })
        let predicate = UIAccessibilityCustomRotorSearchPredicate()
        predicate.searchDirection = .next
        let first = try XCTUnwrap(rotor.itemSearchBlock(predicate)?.targetRange)
        XCTAssertEqual(view.text(in: first), "First")
        let other = UITextView()
        other.text = "Another field"
        predicate.currentItem = UIAccessibilityCustomRotorItemResult(
            targetElement: other,
            targetRange: other.selectedTextRange
        )
        for (direction, expected): (UIAccessibilityCustomRotor.Direction, String) in [
            (.previous, "最后"),
            (.next, "First")
        ] {
            predicate.searchDirection = direction
            let range = try XCTUnwrap(rotor.itemSearchBlock(predicate)?.targetRange)
            XCTAssertEqual(view.text(in: range), expected)
        }
    }

    func testPreviousLinkFromItsLabelDoesNotRepeatItAndUsesCurrentSource() throws {
        let controller = MarkdownEditorController()
        controller.source = "[One](a) and [Two](b)"
        let view = controller.textView
        let rotor = try XCTUnwrap(view.accessibilityCustomRotors?.first { $0.systemRotorType == .link })
        let predicate = UIAccessibilityCustomRotorSearchPredicate()
        predicate.searchDirection = .previous
        func previous(at location: Int) throws -> String {
            let pos = try XCTUnwrap(view.position(from: view.beginningOfDocument, offset: location))
            predicate.currentItem = UIAccessibilityCustomRotorItemResult(
                targetElement: view,
                targetRange: view.textRange(from: pos, to: pos)
            )
            let range = try XCTUnwrap(rotor.itemSearchBlock(predicate)?.targetRange)
            return try XCTUnwrap(view.text(in: range))
        }
        XCTAssertEqual(try previous(at: (controller.source as NSString).range(of: "Two").location), "One")
        let storage = view.textStorage
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: 8), with: "[📝 Revised](a)")
        XCTAssertEqual(try previous(at: (controller.source as NSString).range(of: "Two").location), "📝 Revised")
        storage.endEditing()
        XCTAssertEqual(try previous(at: (controller.source as NSString).range(of: "Two").location), "📝 Revised")
    }
}

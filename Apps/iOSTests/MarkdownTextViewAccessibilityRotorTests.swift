import XCTest
@testable import HiMarkdowniOS

/// `UIAccessibilityCustomRotorSearchPredicate` has no public initializer, so
/// the search callbacks themselves can't be driven from a unit test — this only
/// asserts the rotors are wired up, mirroring the equivalent macOS test. The
/// adjacent-heading and adjacent-link predicates the callbacks delegate to are
/// covered directly, for both platforms, by `MarkdownOutlineTests` in the
/// shared `EditorKit` test target.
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
}

import XCTest
@testable import HiMarkdown

/// `NSAccessibilityCustomRotorSearchParameters` has no public initializer (it
/// is constructed only by the accessibility system/VoiceOver), so the actual
/// rotor search — `rotor(_:resultFor:)` — can only be exercised live; see
/// `MarkdownOutlineTests`' `adjacentHeading`/`adjacentLink` coverage for the
/// pure predicates it delegates to. This just confirms the wiring: the heading
/// and link rotors are both actually registered and do not replace the rotors
/// `NSTextView` already supplies on its own (misspelled words, etc.).
@MainActor
final class MarkdownTextViewAccessibilityRotorTests: XCTestCase {
    func testAccessibilityCustomRotorsIncludesHeadingAndLinkRotors() {
        let container = MarkdownTextViewContainer()
        container.updateText("# Alpha\n\nBody text with a [link](https://example.com).")
        container.applyMarkdownRendering(preservingSelection: true)

        let rotors: [NSAccessibilityCustomRotor] = container.textView.accessibilityCustomRotors()
        XCTAssertTrue(rotors.contains { $0.type == .heading })
        XCTAssertTrue(rotors.contains { $0.type == .link })
    }

    func testAccessibilityCustomRotorsPreservesWhateverNSTextViewAlreadySupplies() {
        let container = MarkdownTextViewContainer()
        container.updateText("plain text, no headings")
        container.applyMarkdownRendering(preservingSelection: true)

        // The heading and link rotors are appended, not substituted for the
        // base list.
        let baseline: [NSAccessibilityCustomRotor] = NSTextView().accessibilityCustomRotors()
        let rotors: [NSAccessibilityCustomRotor] = container.textView.accessibilityCustomRotors()
        XCTAssertEqual(rotors.count, baseline.count + 2)
    }
}

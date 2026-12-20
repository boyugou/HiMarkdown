import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The source-edit core of the rendered-view code-language picker: rewriting a
/// fenced block's info string (language) while preserving the indent and fence
/// run, and leaving the body untouched.
final class MarkdownFencedCodeLanguageEditTests: XCTestCase {
    private func applied(_ text: String, location: Int, language: String) -> String? {
        guard let edit = MarkdownBlockEditor.setFencedCodeLanguageEdit(
            text: text,
            openingFenceLineLocation: location,
            language: language
        ) else {
            return nil
        }
        return (text as NSString).replacingCharacters(in: edit.replacementRange, with: edit.replacementString)
    }

    func testChangesExistingLanguage() {
        let text = "```python\nx = 1\n```"
        XCTAssertEqual(applied(text, location: 0, language: "swift"), "```swift\nx = 1\n```")
    }

    func testAddsLanguageToBareFence() {
        let text = "```\ncode\n```"
        XCTAssertEqual(applied(text, location: 0, language: "rust"), "```rust\ncode\n```")
    }

    func testClearsLanguageWithEmptyString() {
        let text = "```python\nx = 1\n```"
        XCTAssertEqual(applied(text, location: 0, language: ""), "```\nx = 1\n```")
    }

    func testPreservesIndentAndTildeFence() {
        let text = "  ~~~js\n  code\n  ~~~"
        XCTAssertEqual(applied(text, location: 2, language: "ts"), "  ~~~ts\n  code\n  ~~~")
    }

    func testChangesOnlyTheLanguageInAnOpeningFenceWithMetadata() {
        let source = "\u{FEFF}  ~~~~  python\t title=\"示例 📝\" #example  \r\ncode\r\n~~~~"
        XCTAssertEqual(
            applied(source, location: 0, language: "swift"),
            source.replacingOccurrences(of: "python", with: "swift")
        )
    }

    func testClearingLanguageKeepsMetadataWithAnExplicitPlainTextLanguage() {
        let source = "```swift json title=\"An example\"\nlet x = 1\n```"
        XCTAssertEqual(
            applied(source, location: 0, language: ""),
            "```text json title=\"An example\"\nlet x = 1\n```"
        )
    }

    func testReturnsNilOnNonFenceLine() {
        let text = "Just a paragraph."
        XCTAssertNil(MarkdownBlockEditor.setFencedCodeLanguageEdit(
            text: text,
            openingFenceLineLocation: 0,
            language: "swift"
        ))
    }

    func testNoOpWhenLanguageUnchanged() {
        let text = "```swift\nx\n```"
        XCTAssertNil(MarkdownBlockEditor.setFencedCodeLanguageEdit(
            text: text,
            openingFenceLineLocation: 0,
            language: "swift"
        ))
    }
}

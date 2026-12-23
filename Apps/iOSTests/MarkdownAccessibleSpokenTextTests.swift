import MarkdownCore
import XCTest
@testable import HiMarkdowniOS

/// iOS counterpart to the macOS `MarkdownAccessibleSpokenTextTests`: VoiceOver's
/// whole-value read (`accessibilityAttributedValue`, the closest iOS analog to
/// AppKit's per-range `accessibilityAttributedString(for:)`) must not speak a
/// concealed construct's raw source — an image's `![alt](url)` (including a
/// `data:` URL's base64 token), a `$…$`/`$$…$$` LaTeX delimiter pair, or a
/// fenced code block's ` ``` ` delimiters and language tag — one character at
/// a time. These test `accessibilitySpokenValue()` directly (the controller
/// method the override delegates to), per this project's testing constraints
/// — the actual VoiceOver experience needs live device confirmation.
@MainActor
final class MarkdownAccessibleSpokenTextTests: XCTestCase {
    private func renderedController(_ source: String) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.source = source
        controller.applyRendering(preservingSelection: false)
        return controller
    }

    /// These documents have no place, so nobody knows where their pictures are. The
    /// page says so instead of the picture.
    private let notSaved = NSLocalizedString("Save the document to show images from its folder.", comment: "")

    func testImageWithAltTextIsSpokenAsItsAltTextNotRawSource() throws {
        let controller = renderedController("See this: ![a red fox](fox.png) in the snow.")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "See this: a red fox, \(notSaved) in the snow.")
    }

    func testLongDataURLImageIsSpokenAsAltTextNotTheBase64Token() throws {
        let base64Token = String(repeating: "A", count: 500)
        let controller = renderedController("Before. ![diagram](data:image/png;base64,\(base64Token)) After.")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertTrue(spoken.string.hasPrefix("Before. diagram, "), spoken.string)
        XCTAssertFalse(spoken.string.contains(base64Token), "the raw base64 token must not be spoken")
    }

    func testMultipleImagesEachGetTheirOwnAltText() throws {
        let controller = renderedController("![first](a.png) and ![second](b.png).")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "first, \(notSaved) and second, \(notSaved).")
    }

    func testTextWithNoImagesReturnsNilSoTheDefaultValueIsUsed() {
        let controller = renderedController("Just plain prose, no images here at all.")
        XCTAssertNil(controller.accessibilitySpokenValue())
    }

    func testAPictureWithoutAltTextSaysWhyItIsMissing() throws {
        let controller = renderedController("Look: ![](fox.png) there.")
        XCTAssertEqual(try XCTUnwrap(controller.accessibilitySpokenValue()).string, "Look: fox.png, \(notSaved) there.")
    }

    func testInlineMathIsSpokenAsBareLaTeXWithoutDollarDelimiters() throws {
        let controller = renderedController("The area is $a+b$ here.")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "The area is a+b here.")
    }

    func testFencedCodeBlockWithLanguageIsSpokenWithALanguageFrameNotFenceSyntax() throws {
        let controller = renderedController("Before.\n\n```swift\nlet x = 1\n```\n\nAfter.")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "Before.\n\nswift code block: let x = 1\n\nAfter.")
        XCTAssertFalse(spoken.string.contains("```"), "the fence delimiters must not be spoken")
    }

    func testMermaidCodeBlockIsSpokenAsAPlaceholderNotTheRawDiagramSource() throws {
        let controller = renderedController("```mermaid\ngraph TD; A-->B;\n```")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "Mermaid diagram")
        XCTAssertFalse(spoken.string.contains("graph TD"), "the raw diagram DSL must not be spoken")
    }

    func testMathBlockIsSpokenWithAMathFrameAndNoDollarDelimiters() throws {
        let controller = renderedController("$$\nx^2 + y^2 = z^2\n$$")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "Math formula: x^2 + y^2 = z^2")
    }

    func testTableIsSpokenHeaderPairedRowByRowNotAsRawPipes() throws {
        let controller = renderedController("| Name | Age |\n| --- | --- |\n| Ada | 36 |\n| Bob | 41 |")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(
            spoken.string,
            "Table, 2 rows, 2 columns. Row 1: Name: Ada, Age: 36. Row 2: Name: Bob, Age: 41"
        )
        XCTAssertFalse(spoken.string.contains("|"), "the raw pipes must not be spoken")
        XCTAssertFalse(spoken.string.contains("---"), "the separator dashes must not be spoken")
    }

    func testHeaderlessTableReadsBareCellsWithoutColumnPairing() throws {
        let controller = renderedController("| --- | --- |\n| red | 1 |\n| green | 2 |")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "Table, 2 rows, 2 columns. Row 1: red, 1. Row 2: green, 2")
    }

    func testEmptyTableCellIsSpokenAsEmptyNotSilentlySkipped() throws {
        let controller = renderedController("| A | B |\n| --- | --- |\n| x |  |")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(spoken.string, "Table, 1 rows, 2 columns. Row 1: A: x, B: empty")
    }

    func testProseAroundATableIsUntouched() throws {
        let controller = renderedController("Before.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nAfter.")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(
            spoken.string,
            "Before.\n\nTable, 1 rows, 2 columns. Row 1: A: 1, B: 2\n\nAfter."
        )
    }

    func testInlineSpanInsideATableCellDoesNotOverlapTheTableSubstitution() throws {
        // An inline image inside a table cell is superseded by the whole-table
        // substitution rather than producing a second, overlapping range (which
        // would corrupt the back-to-front replacement). See the shared
        // MarkdownAccessibleSpokenText logic.
        let controller = renderedController("| Name | Icon |\n| --- | --- |\n| fox | ![a fox](fox.png) |")
        let spoken = try XCTUnwrap(controller.accessibilitySpokenValue())
        XCTAssertEqual(
            spoken.string,
            "Table, 1 rows, 2 columns. Row 1: Name: fox, Icon: ![a fox](fox.png)"
        )
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// VoiceOver reads a concealed construct's raw source (an image's
/// `![alt](destination)` including a `data:` URL's full base64 token, a
/// `$…$`/`$$…$$` LaTeX delimiter pair, a fenced code block's ` ``` `
/// delimiters and language tag) character by character unless the
/// accessibility text is overridden. These are state-level tests of the
/// API's return value, per this project's documented constraint that the
/// actual VoiceOver navigation experience can only be confirmed live — see
/// `accessibilityAttributedString(for:)`'s own doc comment for the exact
/// scope (constructs fully contained in the requested range).
@MainActor
final class MarkdownAccessibleSpokenTextTests: XCTestCase {
    /// The pictures of the document are still being read; `MissingPictureTests` has those that are missing.
    private func renderedContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.documentURL = URL(fileURLWithPath: "/fixture/Note.md")
        container.renderer.localImageLoader = { _, _ in .loading }
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return container
    }

    func testImageWithAltTextIsSpokenAsItsAltTextNotRawSource() throws {
        let source = "See this: ![a red fox](fox.png) in the snow."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "See this: a red fox in the snow.")
    }

    func testImageWithNoAltTextIsSpokenAsAGenericPlaceholder() throws {
        let source = "Look: ![](fox.png) there."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Look: Image there.")
    }

    func testLongDataURLImageIsSpokenAsAltTextNotTheBase64Token() throws {
        let base64Token = String(repeating: "A", count: 500)
        let source = "Before. ![diagram](data:image/png;base64,\(base64Token)) After."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Before. diagram, This file is not an image. After.")
        XCTAssertFalse(spoken.string.contains(base64Token), "the raw base64 token must not be spoken")
    }

    func testTextWithNoImageIsUnaffected() throws {
        let source = "Just plain prose, no images here at all."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, source)
    }

    func testRequestPartiallyOverlappingAnImageSpanFallsThroughUnmodified() throws {
        // A request landing INSIDE the image's own source (not containing it
        // fully) is intentionally left unmodified -- see the override's own
        // doc comment for why partial-overlap substitution is unsafe.
        let source = "![alt text](fox.png)"
        let container = renderedContainer(source)
        let mid = NSRange(location: 3, length: 4) // lands inside "alt "
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: mid))
        XCTAssertEqual(spoken.string, (source as NSString).substring(with: mid))
    }

    func testMultipleImagesInOneRangeEachGetTheirOwnAltText() throws {
        let source = "![first](a.png) and ![second](b.png)."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "first and second.")
    }

    func testInlineMathIsSpokenAsBareLaTeXWithoutDollarDelimiters() throws {
        let source = "The area is $a+b$ here."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "The area is a+b here.")
    }

    func testFencedCodeBlockWithLanguageIsSpokenWithALanguageFrameNotFenceSyntax() throws {
        let source = "Before.\n\n```swift\nlet x = 1\n```\n\nAfter."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Before.\n\nswift code block: let x = 1\n\nAfter.")
        XCTAssertFalse(spoken.string.contains("```"), "the fence delimiters must not be spoken")
    }

    func testFencedCodeBlockWithNoLanguageIsSpokenWithAGenericFrame() throws {
        let source = "```\nplain\n```"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Code block: plain")
    }

    func testMermaidCodeBlockIsSpokenAsAPlaceholderNotTheRawDiagramSource() throws {
        let source = "```mermaid\ngraph TD; A-->B;\n```"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Mermaid diagram")
        XCTAssertFalse(spoken.string.contains("graph TD"), "the raw diagram DSL must not be spoken")
    }

    func testMathBlockIsSpokenWithAMathFrameAndNoDollarDelimiters() throws {
        let source = "$$\nx^2 + y^2 = z^2\n$$"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Math formula: x^2 + y^2 = z^2")
    }

    func testTableIsSpokenHeaderPairedRowByRowNotAsRawPipes() throws {
        let source = "| Name | Age |\n| --- | --- |\n| Ada | 36 |\n| Bob | 41 |"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(
            spoken.string,
            "Table, 2 rows, 2 columns. Row 1: Name: Ada, Age: 36. Row 2: Name: Bob, Age: 41"
        )
        XCTAssertFalse(spoken.string.contains("|"), "the raw pipes must not be spoken")
        XCTAssertFalse(spoken.string.contains("---"), "the separator dashes must not be spoken")
    }

    func testHeaderlessTableReadsBareCellsWithoutColumnPairing() throws {
        let source = "| --- | --- |\n| red | 1 |\n| green | 2 |"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(
            spoken.string,
            "Table, 2 rows, 2 columns. Row 1: red, 1. Row 2: green, 2"
        )
    }

    func testEmptyTableCellIsSpokenAsEmptyNotSilentlySkipped() throws {
        let source = "| A | B |\n| --- | --- |\n| x |  |"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Table, 1 rows, 2 columns. Row 1: A: x, B: empty")
    }

    func testTwoSeparateTablesEachReadOnTheirOwn() throws {
        let source = """
        | A | B |
        | --- | --- |
        | 1 | 2 |

        | C | D |
        | --- | --- |
        | 3 | 4 |
        """
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(
            spoken.string,
            "Table, 1 rows, 2 columns. Row 1: A: 1, B: 2\n\nTable, 1 rows, 2 columns. Row 1: C: 3, D: 4"
        )
    }

    func testFootnotesAreSpokenWithTheirNumbers() throws {
        let source = "One[^b] and two[^a], but not[^c].\n\n[^a]: Second note.\n[^b]: First note."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, """
        One, footnote 1 and two, footnote 2, but not[^c].

        footnote 2: Second note.
        footnote 1: First note.
        """)
    }

    func testProseAroundATableIsUntouched() throws {
        let source = "Before.\n\n| A | B |\n| --- | --- |\n| 1 | 2 |\n\nAfter."
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(
            spoken.string,
            "Before.\n\nTable, 1 rows, 2 columns. Row 1: A: 1, B: 2\n\nAfter."
        )
    }

    func testEscapedPipeInACellStaysLiteralInTheSpokenReading() throws {
        let source = "| Key | Value |\n| --- | --- |\n| ratio | a \\| b |"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(spoken.string, "Table, 1 rows, 2 columns. Row 1: Key: ratio, Value: a | b")
    }

    func testInlineSpanInsideATableCellDoesNotOverlapTheTableSubstitution() throws {
        // The parser emits inline spans (images, inline math) inside table
        // cells; the whole-table substitution supersedes them so the two ranges
        // never overlap (an overlap would corrupt the back-to-front replace the
        // override applies). The cell reads its raw source here, which is the
        // accepted trade for correctness on this rare shape.
        let source = "| Name | Icon |\n| --- | --- |\n| fox | ![a fox](fox.png) |"
        let container = renderedContainer(source)
        let full = NSRange(location: 0, length: (source as NSString).length)
        let spoken = try XCTUnwrap(container.textView.accessibilityAttributedString(for: full))
        XCTAssertEqual(
            spoken.string,
            "Table, 1 rows, 2 columns. Row 1: Name: fox, Icon: ![a fox](fox.png)"
        )
    }
}

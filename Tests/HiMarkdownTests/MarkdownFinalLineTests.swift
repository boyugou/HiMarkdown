import AppKit
import EditorKit
import MarkdownCore
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownFinalLineTests: XCTestCase {
    func testOnlyAnOpenCodeOrMathBlockKeepsItsStyleOnTheNextLine() {
        for source in [
            "",
            "# T\n",
            "T\n===\n",
            "---\n",
            "```\nx\n```\n",
            "$$\nx\n$$\n",
            "- a\n",
            "> q\n",
            "Text\n",
            "Text\r\n"
        ] {
            XCTAssertTrue(MarkdownFinalLine.startsBodyText(after: MarkdownParser().parse(source).blocks), source)
        }
        for source in ["```\n", "```\nx\n", "$$\nx\n"] {
            XCTAssertFalse(MarkdownFinalLine.startsBodyText(after: MarkdownParser().parse(source).blocks), source)
        }
    }

    /// Most files end in a line break, so this is where the caret goes to
    /// continue a document that was just opened.
    func testTheLastEmptyLineIsAsTallAsTheTextTypedThere() throws {
        for source in [
            "# T\n",
            "T\n===\n",
            "---\n",
            "```\nx\n```\n",
            "$$\nx\n$$\n",
            "[TOC]\n",
            "| a |\n| - |\n| b |\n",
            "- a\n",
            "> q\n",
            "Text\n\n",
            "Text\r\n\r\n"
        ] {
            let editor = makeMarkdownTextViewFocusedEditor()
            let view = editor.container.textView
            let layoutManager = try XCTUnwrap(view.layoutManager), textContainer = try XCTUnwrap(view.textContainer)
            editor.container.updateText(source)
            let end = (source as NSString).length
            view.setSelectedRange(NSRange(location: end, length: 0))
            editor.container.applyMarkdownRendering(preservingSelection: true)
            layoutManager.ensureLayout(for: textContainer)
            let empty = layoutManager.extraLineFragmentRect
            view.insertText("A", replacementRange: NSRange(location: end, length: 0))
            editor.container.applyMarkdownRendering(preservingSelection: true)
            layoutManager.ensureLayout(for: textContainer)
            let typed = layoutManager.lineFragmentRect(
                forGlyphAt: layoutManager.glyphIndexForCharacter(at: end), effectiveRange: nil
            )
            XCTAssertEqual(empty.minY, typed.minY, accuracy: 0.5, source)
            XCTAssertEqual(empty.height, typed.height, accuracy: 0.5, source)
        }
    }
}

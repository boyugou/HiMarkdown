import MarkdownCore
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A key typed anywhere in a long document parses the lines around it, not the document.
@MainActor
final class MarkdownTypingParseCostTests: XCTestCase {
    /// The caret stands at `^`; the keys are typed one after another.
    private static let places: [(name: String, block: String, keys: [String])] = [
        ("paragraph word", "Ordinary wo^rds are here to type in.\n", ["x"]),
        ("paragraph space", "Ordinary wo^rds are here to type in.\n", [" "]),
        ("paragraph end", "Ordinary words are here to type in^\n", ["x", " ", ".", ","]),
        ("return in paragraph", "Ordinary words^ are here to type in.\n", ["\n"]),
        ("return at end", "Ordinary words are here.^\n", ["\n"]),
        ("first char on blank", "Ordinary words.\n\n^\n\nMore.\n", ["x"]),
        ("heading", "## Ordinary wo^rds\n", ["x"]),
        ("list", "- One\n- Tw^o\n- Three\n", ["x"]),
        ("return in list", "- One\n- Two^\n- Three\n", ["\n"]),
        ("ordered list", "1. One\n2. Tw^o\n3. Three\n", ["x"]),
        ("task", "- [ ] One\n- [ ] Tw^o\n", ["x"]),
        ("quote", "> One\n> Tw^o\n", ["x"]),
        ("alert title line", "> [!TIP]^\n> One\n", [" "]),
        ("alert body", "> [!TIP]\n> One tw^o three\n> Four\n", ["x"]),
        ("alert last", "> [!TIP]\n> One\n> Fo^ur\n", ["x"]),
        ("code first", "```swift\nlet a^ = 1\nlet b = 2\nlet c = 3\nlet d = 4\n```\n", ["x"]),
        ("code middle", "```swift\nlet a = 1\nlet b = 2\nlet c^ = 3\nlet d = 4\nlet e = 4\n```\n", ["x"]),
        ("code last", "```swift\nlet a = 1\nlet b = 2\nlet c = 3\nlet d^ = 4\n```\n", ["x"]),
        ("code return", "```swift\nlet a = 1\nlet b = 2\nlet c = 3\nlet d = 4^\n```\n", ["\n"]),
        ("code star", "```swift\nlet a = 1\nlet b = 2 ^\nlet c = 3\nlet d = 4\n```\n", ["*"]),
        ("math first", "$$\nx^ + y\n$$\n", ["x"]),
        ("math only underscore", "$$\nx^ + y\n+ z\n+ w\n$$\n", ["_"]),
        ("footnote", "[^n]: Ordinary wo^rds are here to type in.\n", ["x"]),
        ("term", "Te^rm\n: Ordinary words are here\n", ["x"]),
        ("description", "Term\n: Ordinary wo^rds are here\n", ["x"]),
        ("table row", "| A | B |\n| --- | --- |\n| 1 | wo^rds |\n| 2 | words |\n", ["x"]),
        ("inside bold", "Some **bo^ld** words here.\n", ["x"]),
        ("after bold", "Some **bold**^ words here.\n", ["x"]),
        ("inside code span", "Some `co^de` words here.\n", ["x"]),
        ("inside link", "Some [li^nk](https://example.com) words here.\n", ["x"]),
        ("link opener", "Some ^words here.\n", ["["]),
        ("star", "Some ^words here.\n", ["*"]),
        ("html block", "<div>\nwo^rds\n</div>\n", ["x"]),
        ("indented code", "Before.\n\n    let a = 1\n    let b^ = 2\n", ["x"]),
        ("comment", "<!-- a wo^rd -->\n", ["x"])
    ]

    func testTypingInAnyBlockParsesOnlyItsSurroundings() throws {
        let filler = LargeMarkdownFixture.make(byteCount: 12000)
        for place in Self.places {
            let block = place.block.replacingOccurrences(of: "[^n]", with: "[@n]")
            let marked = filler + "\n\nBefore.\n\n" + block + "\nAfter.\n\n" + filler
            let caret = (marked as NSString).range(of: "^", range: NSRange(
                location: (filler as NSString).length, length: (block as NSString).length + 12
            ))
            XCTAssertNotEqual(caret.location, NSNotFound, place.name)
            let source = (marked as NSString).replacingCharacters(in: caret, with: "")
                .replacingOccurrences(of: "[@n]", with: "[^n]")
            let container = MarkdownTextViewContainer()
            container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
            let coordinator = MarkdownEditorCoordinator(text: .constant(source))
            container.textView.delegate = coordinator
            container.updateText(source)
            container.textView.setSelectedRange(NSRange(location: caret.location, length: 0))
            container.applyMarkdownRendering(preservingSelection: true)
            let before = container.parseStatistics
            for key in place.keys {
                container.textView.insertText(key, replacementRange: container.textView.selectedRange())
                container.applyMarkdownRendering(preservingSelection: true)
            }
            let after = container.parseStatistics
            XCTAssertEqual(after.fullParses, before.fullParses, place.name)
            XCTAssertEqual(after.nestedFullScans, before.nestedFullScans, place.name)
            XCTAssertGreaterThan(after.incrementalParses, before.incrementalParses, place.name)
            withExtendedLifetime(coordinator) {}
        }
    }

    /// A reference shows the text of its note, which can be anywhere in the document.
    func testTypingInAFootnoteUpdatesItsReferencesElsewhere() throws {
        let filler = String(repeating: "Plain words that stay the same.\n\n", count: 60)
        let source = "Text[^a] and[^b] here.\n\n" + filler + "[^a]: first\n\n[^b]: second\n\n" + filler
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        let coordinator = MarkdownEditorCoordinator(text: .constant(source))
        container.textView.delegate = coordinator
        container.updateText(source)
        let end = NSMaxRange((source as NSString).range(of: "[^a]: first"))
        container.textView.setSelectedRange(NSRange(location: end, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let before = container.parseStatistics.fullParses

        container.textView.insertText("!", replacementRange: container.textView.selectedRange())
        container.applyMarkdownRendering(preservingSelection: true)

        XCTAssertEqual(container.parseStatistics.fullParses, before)
        let storage = try XCTUnwrap(container.textView.textStorage)
        func note(at needle: String) -> String? {
            let location = (storage.string as NSString).range(of: needle).location + 2
            return storage.attribute(.hiMarkdownToolTip, at: location, effectiveRange: nil) as? String
        }
        XCTAssertEqual(note(at: "[^a]"), "first!")
        XCTAssertEqual(note(at: "[^b]"), "second")
        withExtendedLifetime(coordinator) {}
    }
}

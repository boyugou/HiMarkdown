import XCTest
import MarkdownCore
@testable import HiMarkdown
@testable import MarkdownRender

/// The container skips the badge pass while the document has no `[![` opener and an
/// edit adds none. These pin that a badge formed, completed, or removed by typing is
/// still found or dropped exactly when a whole-document pass would.
@MainActor
final class MarkdownBadgeOpenerTrackingTests: XCTestCase {
    private func makeContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        container.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return container
    }

    private func edit(_ container: MarkdownTextViewContainer, replacing range: NSRange, with text: String) {
        container.textView.textStorage?.replaceCharacters(in: range, with: text)
        container.textView.setSelectedRange(NSRange(location: range.location + (text as NSString).length, length: 0))
        container.recordPendingSourceEdit(affectedRange: range)
        container.applyMarkdownRendering(preservingSelection: true)
    }

    private func wholeDocumentBadgeCount(_ container: MarkdownTextViewContainer) -> Int {
        let document = MarkdownParser().parse(container.textView.string)
        return MarkdownParser().linkedImageSpans(document.source, blocks: document.blocks).count
    }

    private var filler: String { String(repeating: "Filler paragraph with plain words.\n\n", count: 40) }

    func testOpenerHelperFindsOnlyTheLiteralOpenerInsideTheRange() {
        XCTAssertTrue(MarkdownParser.containsLinkedImageOpener(in: "a [![b](c)](d)"))
        XCTAssertFalse(MarkdownParser.containsLinkedImageOpener(in: "a [!b] ![c]"))
        XCTAssertTrue(MarkdownParser.containsLinkedImageOpener(in: "xx[![yy", range: NSRange(location: 2, length: 3)))
        XCTAssertFalse(MarkdownParser.containsLinkedImageOpener(in: "xx[![yy", range: NSRange(location: 0, length: 4)))
        XCTAssertFalse(MarkdownParser.containsLinkedImageOpener(in: "ab", range: NSRange(location: 0, length: 50)))
    }

    func testTypingAWholeBadgeIntoADocumentWithoutOneFindsIt() {
        let container = makeContainer(filler + "tail\n")
        XCTAssertEqual(container.lastRenderedHasBadgeOpener, false)

        let at = (container.textView.string as NSString).range(of: "tail").location
        edit(container, replacing: NSRange(location: at, length: 0), with: "[![alt](i.png)](https://example.com) ")
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, 1)
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, wholeDocumentBadgeCount(container))
        XCTAssertEqual(container.lastRenderedHasBadgeOpener, true)
    }

    func testCompletingABadgeOneCharacterAtATimeFindsItOnTheLastCharacter() {
        let container = makeContainer(filler + "tail\n")
        let at = (container.textView.string as NSString).range(of: "tail").location
        let typed = "[![alt](i.png)](u)"
        var location = at
        for character in typed {
            edit(container, replacing: NSRange(location: location, length: 0), with: String(character))
            location += 1
            XCTAssertEqual(
                container.lastRenderedLinkedImages?.count, wholeDocumentBadgeCount(container),
                "after typing \(String(typed.prefix(location - at)).debugDescription)"
            )
        }
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, 1)
    }

    func testDeletingTheOpenerRemovesTheBadgeAndClearsTheFlag() {
        let container = makeContainer(filler + "[![alt](i.png)](u)\n")
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, 1)
        XCTAssertEqual(container.lastRenderedHasBadgeOpener, true)

        let at = (container.textView.string as NSString).range(of: "[![alt]").location
        edit(container, replacing: NSRange(location: at, length: 1), with: "")
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, 0)
        XCTAssertEqual(container.lastRenderedLinkedImages?.count, wholeDocumentBadgeCount(container))
        XCTAssertEqual(container.lastRenderedHasBadgeOpener, false)
    }
}

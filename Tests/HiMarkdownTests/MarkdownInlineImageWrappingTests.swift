import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownInlineImageWrappingTests: XCTestCase {
    func testProseAndSelectionReflowAfterResizingAnEditorWithAnInlineImage() async throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 240, height: 105))
            .write(to: folder.appendingPathComponent("chart.png"))
        let source = """
        # Coastal notebook

        ![Tide chart](./chart.png)

        Compare ![the chart inline](./chart.png) with last week.
        """ + "\n"
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let textView = container.textView
        let manager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)
        manager.delegate = container.spellCheckLayoutDelegate
        container.documentURL = folder.appendingPathComponent("Note.md")
        host.window.setContentSize(NSSize(width: 616, height: 520))
        container.layoutSubtreeIfNeeded()
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        manager.ensureLayout(for: textContainer)

        let string = source as NSString
        let image = string.range(of: "the chart inline")
        try await waitForLocalImageRender {
            container.sourceTextStorage
                .attribute(.hiMarkdownImagePreview, at: image.location, effectiveRange: nil) != nil
        }
        manager.ensureLayout(for: textContainer)
        let trailingWord = string.range(of: "week.")
        func lineRect(at location: Int) -> NSRect {
            manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: location), effectiveRange: nil)
        }
        func resize(to width: CGFloat) {
            host.window.setContentSize(NSSize(width: width, height: 520))
            container.layoutSubtreeIfNeeded()
            container.finalizeDeferredWidthTracking()
            manager.ensureLayout(for: textContainer)
        }

        XCTAssertNotNil(container.sourceTextStorage.attribute(
            .hiMarkdownImagePreview,
            at: image.location,
            effectiveRange: nil
        ))
        XCTAssertEqual(lineRect(at: trailingWord.location).minY, lineRect(at: image.location).minY)

        let originalWidth = textContainer.size.width
        resize(to: 379)
        XCTAssertLessThan(textContainer.size.width, originalWidth)
        XCTAssertEqual(textContainer.size.width, container.currentTextColumnWidth(), accuracy: 0.5)
        XCTAssertGreaterThan(lineRect(at: trailingWord.location).minY, lineRect(at: image.location).minY)

        let wordGlyphs = manager.glyphRange(forCharacterRange: trailingWord, actualCharacterRange: nil)
        let wordRect = manager.boundingRect(forGlyphRange: wordGlyphs, in: textContainer)
        XCTAssertLessThanOrEqual(wordRect.maxX, textContainer.size.width)
        let wordStart = NSPoint(
            x: wordRect.minX + textView.textContainerOrigin.x + 1,
            y: wordRect.midY + textView.textContainerOrigin.y
        )
        XCTAssertEqual(textView.characterIndexForInsertion(at: wordStart), trailingWord.location)

        textView.setSelectedRange(trailingWord)
        resize(to: 616)
        XCTAssertEqual(textContainer.size.width, originalWidth, accuracy: 0.5)
        XCTAssertEqual(lineRect(at: trailingWord.location).minY, lineRect(at: image.location).minY)
        XCTAssertEqual(textView.selectedRange(), trailingWord)
        XCTAssertEqual(textView.string, source)
    }
}

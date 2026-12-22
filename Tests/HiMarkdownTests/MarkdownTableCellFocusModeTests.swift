import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTableCellFocusModeTests: XCTestCase {
    func testFocusModeFollowsNativeTableEditorFromEitherSide() async throws {
        let source = """
        A paragraph above the grid.

        | Label | Notes |
        | --- | --- |
        | A | Pending |
        | B | Ready |

        After the grid, another paragraph.

        One more paragraph.
        """
        let nsSource = source as NSString
        let carrier = nsSource.range(of: "| Label").location
        let above = nsSource.range(of: "A paragraph").location
        let below = nsSource.range(of: "After the grid").location
        let inactive = nsSource.range(of: "One more paragraph").location

        for theme: EditorTheme in [.daylight, .midnight] {
            let host = makeMarkdownTextViewFocusedEditor()
            let container = host.container
            let view = container.textView
            host.window.layoutIfNeeded()
            let palette = ThemePalette(theme: theme)
            container.renderSettings = EditorRenderSettings(
                bodyFontSize: 17,
                lineHeightMultiple: 1.18,
                palette: palette
            )
            container.updateText(source)
            let storage = try XCTUnwrap(view.textStorage)

            func color(at location: Int) -> NSColor? {
                storage.attribute(.foregroundColor, at: location, effectiveRange: nil) as? NSColor
            }

            for (row, previous) in [(1, above), (2, below)] {
                view.setSelectedRange(NSRange(location: previous, length: 0))
                container.focusMode = true
                container.applyMarkdownRendering(preservingSelection: true)
                let dimmed = try XCTUnwrap(color(at: inactive))
                XCTAssertNotEqual(color(at: previous), dimmed)

                XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: row, displayColumn: 1))
                await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
                let first = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
                XCTAssertTrue(host.window.firstResponder === first)
                XCTAssertEqual(color(at: above), dimmed)
                XCTAssertEqual(color(at: below), dimmed)
                XCTAssertEqual(color(at: inactive), dimmed)
                XCTAssertEqual(color(at: carrier), .clear)
                XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
                XCTAssertEqual(view.selectedRange().location, previous)

                if row == 1 {
                    try captureAffordance(
                        view,
                        rect: view.visibleRect,
                        name: "table-cell-focus-\(theme.name.lowercased())"
                    )
                    first.doCommand(by: #selector(NSResponder.insertTab(_:)))
                    let second = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
                    XCTAssertTrue(host.window.firstResponder === second)
                    XCTAssertFalse(first === second)
                    XCTAssertEqual(color(at: above), dimmed)
                    XCTAssertEqual(color(at: below), dimmed)
                }

                let input = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
                input.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
                try await waitForTableFocusToEnd(in: container)
                XCTAssertTrue(host.window.firstResponder === view)
                XCTAssertNil(view.activeTableCellField)
                XCTAssertEqual(view.selectedRange().location, below)
                XCTAssertNotEqual(color(at: below), dimmed)
                XCTAssertEqual(color(at: above), dimmed)
                XCTAssertEqual(view.string, source)
            }
        }
    }

    func testLeavingDistantQuotedTableForAnotherControlKeepsTheReadingPosition() async throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        let view = container.textView
        host.window.layoutIfNeeded()
        let paragraphs = (1...80)
            .map { "Paragraph \($0) with enough text to separate the two editing locations in this test." }
        let table = "> | Key | Value |\n> | --- | --- |\n> | Item | Ready |"
        let source = (paragraphs + [table, "After the grid."]).joined(separator: "\n\n")
        let nsSource = source as NSString
        let carrier = nsSource.range(of: "| Key").location
        let unaffected = nsSource.range(of: "Paragraph 40 ")
        let storage = try XCTUnwrap(view.textStorage)
        container.updateText(source)
        // Let the first in-window render finish before measuring partial invalidation.
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        container.finalizeDeferredWidthTracking()
        view.setSelectedRange(NSRange(location: 0, length: 0))
        container.focusMode = true
        let activeColor = storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        let dimmed = storage.attribute(.foregroundColor, at: unaffected.location, effectiveRange: nil) as? NSColor
        XCTAssertNotEqual(activeColor, dimmed)

        let sentinel = NSAttributedString.Key("unaffectedParagraph")
        storage.addAttribute(sentinel, value: true, range: unaffected)
        let grid = try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        view.scrollToVisible(grid.rect)
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: carrier, displayRow: 1, displayColumn: 1))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let input = try XCTUnwrap(view.activeTableCellField?.currentEditor())
        XCTAssertTrue(host.window.firstResponder === input)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, dimmed)
        XCTAssertNotNil(storage.attribute(sentinel, at: unaffected.location, effectiveRange: nil))
        XCTAssertNotNil(view.blockImageGlyphDrawRect(forCarrierAt: carrier))
        let clip = container.scrollView.contentView
        XCTAssertGreaterThan(clip.bounds.minY, clip.bounds.height)
        // Dimming the first paragraph again gives it an estimated height, which
        // moves the table and the scroll position together.
        func tableInWindow() throws -> CGFloat {
            try XCTUnwrap(view.blockImageGlyphDrawRect(forCarrierAt: carrier)).rect.minY - clip.bounds.minY
        }
        let position = try tableInWindow()

        let otherField = NSTextField(frame: NSRect(x: 10, y: 10, width: 100, height: 24))
        container.addSubview(otherField)
        XCTAssertTrue(host.window.makeFirstResponder(otherField))
        try await waitForTableFocusToEnd(in: container)
        XCTAssertTrue(host.window.firstResponder === otherField.currentEditor())
        XCTAssertNil(view.activeTableCellField)
        XCTAssertEqual(storage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor, activeColor)
        XCTAssertNotNil(storage.attribute(sentinel, at: unaffected.location, effectiveRange: nil))
        XCTAssertEqual(try tableInWindow(), position, accuracy: 1)
        XCTAssertEqual(view.string, source)
    }

    private func waitForTableFocusToEnd(in container: MarkdownTextViewContainer) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(1)
        while container.lastRenderedSnapshot?.tableFocusRange != nil && clock.now < deadline {
            try await clock.sleep(for: .milliseconds(10))
        }
        XCTAssertNil(container.lastRenderedSnapshot?.tableFocusRange)
    }
}

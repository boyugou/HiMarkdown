import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTableCellGrowthTests: XCTestCase {
    private func open(_ source: String, row: Int, column: Int) async throws
        -> (MarkdownTextViewFocusedEditor, MarkdownTableCellField, NSTextView) {
        let host = makeMarkdownTextViewFocusedEditor()
        host.container.layoutSubtreeIfNeeded()
        host.container.updateText(source)
        host.container.applyMarkdownRendering(preservingSelection: true)
        let view = host.container.textView
        let storage = try XCTUnwrap(view.textStorage)
        let table = try XCTUnwrap((0..<storage.length).first {
            storage.attribute(.hiMarkdownBlockImageGlyph, at: $0, effectiveRange: nil) != nil
        })
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: table, displayRow: row, displayColumn: column))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        return (host, field, try XCTUnwrap(field.currentEditor() as? NSTextView))
    }

    private func type(_ text: String, in editor: NSTextView) {
        editor.insertText(text, replacementRange: NSRange(location: 0, length: editor.string.utf16.count))
    }

    /// The whole text of the field editor, in the coordinates of the document.
    private func textFrame(_ editor: NSTextView, in view: NSView) throws -> NSRect {
        let manager = try XCTUnwrap(editor.layoutManager), container = try XCTUnwrap(editor.textContainer)
        manager.ensureLayout(for: container)
        let used = manager.usedRect(for: container)
        return editor.convert(
            used.offsetBy(dx: editor.textContainerOrigin.x, dy: editor.textContainerOrigin.y),
            to: view
        )
    }

    func testLongDraftGrowsOverTheRowsBelowAndShrinksAgain() async throws {
        let source = "| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n| Ledge | Mussels |\n| Sand | Shells |\n\nAfter."
        let (host, field, editor) = try await open(source, row: 1, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        let row = field.frame

        type("Hermit crabs", in: editor)
        XCTAssertEqual(field.frame, row, "one line keeps its row")

        type(String(repeating: "Hermit crabs in the shallows. ", count: 8), in: editor)
        XCTAssertEqual(field.frame.origin, row.origin)
        XCTAssertEqual(field.frame.width, row.width)
        XCTAssertGreaterThan(field.frame.height, row.height * 2)
        XCTAssertTrue(field.frame.insetBy(dx: 0, dy: -0.5).contains(try textFrame(editor, in: view)), "all of it shows")
        let clip = try XCTUnwrap(editor.superview as? NSClipView)
        XCTAssertGreaterThanOrEqual(clip.frame.height + 1, try textFrame(editor, in: view).height)
        XCTAssertEqual(clip.bounds.minY, editor.frame.minY, accuracy: 0.5, "it is not scrolled")
        XCTAssertEqual(view.string, source, "the document waits for the draft")

        type("Crabs", in: editor)
        XCTAssertEqual(field.frame, row)
    }

    func testDraftAtTheEndOfTheDocumentGrowsUpward() async throws {
        let rows = (1...30).map { "| Pool \($0) | Crabs |\n" }.joined()
        let (host, field, editor) = try await open("| Pool | Found |\n| --- | --- |\n\(rows)", row: 30, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        type(String(repeating: "Hermit crabs in the shallows. ", count: 14), in: editor)
        XCTAssertLessThanOrEqual(field.frame.maxY, view.bounds.maxY + 0.5)
        XCTAssertGreaterThanOrEqual(field.frame.maxY, try XCTUnwrap(field.editContext).cellFrame.maxY - 0.5)
        XCTAssertTrue(field.frame.insetBy(dx: 0, dy: -0.5).contains(try textFrame(editor, in: view)))
    }

    func testDraftTallerThanTheWindowScrollsToItsCaret() async throws {
        let more = String(repeating: "More.\n\n", count: 40)
        let source = "\(more)| Pool | Found |\n| --- | --- |\n| Shelf | Crabs |\n\n\(more)"
        let (host, field, editor) = try await open(source, row: 1, column: 1)
        defer { withExtendedLifetime(host) {} }
        let view = host.container.textView
        for _ in 0..<60 {
            editor.insertText("Hermit crabs in the shallows. ", replacementRange: editor.selectedRange())
        }
        XCTAssertLessThanOrEqual(field.frame.height, view.visibleRect.height)
        let line = editor.convert(try XCTUnwrap(field.insertionLineRect(in: editor)), to: view)
        XCTAssertTrue(view.visibleRect.insetBy(dx: 0, dy: -1).intersects(line))
        XCTAssertLessThanOrEqual(line.maxY, view.visibleRect.maxY + 1)
        XCTAssertGreaterThanOrEqual(line.minY, view.visibleRect.minY - 1)
    }
}

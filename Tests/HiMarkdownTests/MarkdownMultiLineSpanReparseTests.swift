import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// An incremental edit on the second line of a span that crosses a soft line
/// break (multi-line emphasis / link / inline math) must NOT drop the span: the
/// edited line's slice excludes the opener on the prior line, so the editor falls
/// back to a full reparse for edits that land inside such a span.
@MainActor
final class MarkdownMultiLineSpanReparseTests: XCTestCase {
    private func renderedContainer(_ source: String) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        container.updateText(source)
        container.applyMarkdownRendering(preservingSelection: true)
        return container
    }

    private func insert(_ text: String, at location: Int, in container: MarkdownTextViewContainer) {
        container.textView.textStorage?.replaceCharacters(in: NSRange(location: location, length: 0), with: text)
        container.recordPendingSourceEdit(affectedRange: NSRange(location: location, length: 0))
    }

    private func fullRange(of container: MarkdownTextViewContainer) -> NSRange {
        NSRange(location: 0, length: (container.textView.string as NSString).length)
    }

    func testMultiLineEmphasisIsCapturedAfterRender() {
        let container = renderedContainer("intro.\n\n*foo\nbar* tail.\n")
        XCTAssertFalse(
            container.lastRenderedMultiLineSpanRanges.isEmpty,
            "the cross-line emphasis span is captured for the incremental guard"
        )
        XCTAssertGreaterThan(container.lastRenderedNestedEmphasisSpans?.count ?? 0, 0)
    }

    func testEditingSecondLineOfMultiLineEmphasisForcesFullReparse() {
        let container = renderedContainer("intro.\n\n*foo\nbar* tail.\n")
        let editLoc = (container.textView.string as NSString).range(of: "bar").location + 1
        insert("X", at: editLoc, in: container)

        XCTAssertEqual(
            container.pendingReparseRange,
            fullRange(of: container),
            "an edit inside a multi-line span widens the reparse window to the whole document"
        )

        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertGreaterThan(
            container.lastRenderedNestedEmphasisSpans?.count ?? 0,
            0,
            "the cross-line emphasis survives the edit instead of going stale"
        )
    }

    func testOrdinaryParagraphEditStaysWindowed() {
        let container = renderedContainer("first paragraph here.\n\nsecond paragraph here.\n")
        XCTAssertTrue(container.lastRenderedMultiLineSpanRanges.isEmpty)
        let editLoc = (container.textView.string as NSString).range(of: "second").location + 1
        insert("X", at: editLoc, in: container)

        XCTAssertNotEqual(
            container.pendingReparseRange,
            fullRange(of: container),
            "an ordinary local edit keeps a narrow incremental reparse window"
        )
    }
}

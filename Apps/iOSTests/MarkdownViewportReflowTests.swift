import MarkdownRender
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class MarkdownViewportReflowTests: XCTestCase {
    private func editor(source: String, width: CGFloat = 390) -> MarkdownEditorController {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: width, height: 600)
        controller.source = source
        controller.textView.layoutIfNeeded()
        return controller
    }

    private func resize(_ view: MarkdownTextView, width: CGFloat, height: CGFloat = 600) {
        view.frame.size = CGSize(width: width, height: height)
        view.layoutIfNeeded()
        view.layoutManager.ensureLayout(for: view.textContainer)
    }

    private func grid(in view: MarkdownTextView) throws -> MarkdownBlockImageGlyph {
        try XCTUnwrap(view.textStorage.attribute(
            .hiMarkdownBlockImageGlyph,
            at: 0,
            effectiveRange: nil
        ) as? MarkdownBlockImageGlyph)
    }

    func testReadingTableReflowsWhenNarrowGuttersStayTheSame() throws {
        let detail = String(repeating: "Ordinary words wrap to the available column width. ", count: 5)
        let source = "| Name | Value |\n| --- | --- |\n| \(detail) | 1 |\n\nAfter."
        let controller = editor(source: source)
        let view = controller.textView
        let selection = view.selectedRange
        let narrowHeight = try grid(in: view).drawSize.height
        var sourceChanges = 0
        controller.onSourceChange = { _ in sourceChanges += 1 }
        for width: CGFloat in [620, 280, 900, 1050, 390] {
            resize(view, width: width)
            let actual = try grid(in: view).drawSize
            let expected = try grid(in: editor(source: source, width: width).textView).drawSize
            XCTAssertEqual(actual.width, expected.width, accuracy: 0.5)
            XCTAssertEqual(actual.height, expected.height, accuracy: 0.5)
            if width == 620 { XCTAssertLessThan(actual.height, narrowHeight) }
            XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
            XCTAssertEqual(view.selectedRange, selection)
            XCTAssertNil(controller.activeCellField)
        }
        XCTAssertEqual(sourceChanges, 0, "viewport changes must not save or modify the document")
    }

    func testReadingImageRefitsWithoutAnEditOrSelectionChange() throws {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 1000, height: 500)).image { context in
            UIColor.systemIndigo.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1000, height: 500))
        }
        let data = try XCTUnwrap(image.pngData()).base64EncodedString()
        let source = "![Landscape](data:image/png;base64,\(data))\n\nAfter."
        let controller = editor(source: source)
        for width: CGFloat in [620, 280, 900, 390] {
            resize(controller.textView, width: width)
            let preview = try XCTUnwrap(controller.textView.textStorage.attribute(
                .hiMarkdownImagePreview, at: 2, effectiveRange: nil
            ) as? MarkdownImagePreview)
            let expected = try XCTUnwrap(editor(source: source, width: width).textView.textStorage.attribute(
                .hiMarkdownImagePreview, at: 2, effectiveRange: nil
            ) as? MarkdownImagePreview)
            XCTAssertEqual(preview.bounds.width, expected.bounds.width, accuracy: 0.5)
            XCTAssertEqual(preview.bounds.height, preview.bounds.width / 2, accuracy: 0.5)
            let imageRange = (source as NSString).lineRange(for: NSRange(location: 0, length: 0))
            let layout = controller.textView.layoutManager
            var lines = 0
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(
                forCharacterRange: imageRange,
                actualCharacterRange: nil
            )) { _, _, _, _, _ in
                lines += 1
            }
            XCTAssertEqual(lines, 1, "hidden image source must not reserve extra image-height lines")
            controller.textView.textStorage.enumerateAttribute(.backgroundColor, in: imageRange) { value, _, _ in
                XCTAssertNil(value, "a rendered image must not retain the source badge background")
            }
            XCTAssertLessThanOrEqual(controller.textView.contentSize.width, width + 0.5)
            XCTAssertEqual(Array(controller.source.utf8), Array(source.utf8))
        }
    }

    func testWidthNotificationsFollowTheTextColumnNotTheOuterFrame() {
        let view = MarkdownTextView()
        var notifications = 0
        view.onContentWidthChange = { notifications += 1 }
        resize(view, width: 390)
        notifications = 0
        resize(view, width: 620)
        XCTAssertEqual(notifications, 1, "fixed gutters still change the usable width")
        resize(view, width: 620, height: 400)
        XCTAssertEqual(notifications, 1, "keyboard and height changes do not re-render")
        resize(view, width: 900)
        XCTAssertEqual(notifications, 2)
        resize(view, width: 1050)
        XCTAssertEqual(notifications, 2, "moving a centered column does not re-render")
        view.bounds.origin.y += 50
        view.layoutIfNeeded()
        XCTAssertEqual(notifications, 2, "scrolling does not re-render")
        view.bodyFontSize = 20
        view.layoutIfNeeded()
        XCTAssertEqual(notifications, 3, "a changed reading measure needs a new render")
        XCTAssertEqual(
            view.bounds.width - view.textContainerInset.left - view.textContainerInset.right,
            800,
            accuracy: 0.01,
            "the column grows with the text, so a line holds the same number of words"
        )
    }

    func testResizeKeepsCompositionAndReflowsAfterItCommits() async throws {
        let source = "| Name | Value |\n| --- | --- |\n| A wrapped table beside native input | 1 |\n\nDraft: "
        let controller = editor(source: source)
        let view = controller.textView
        view.selectedRange = NSRange(location: source.utf16.count, length: 0)
        view.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        let draft = controller.source
        let selection = view.selectedRange
        let oldWidth = try grid(in: view).drawSize.width
        resize(view, width: 620)
        XCTAssertNotNil(view.markedTextRange)
        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertEqual(Array(controller.source.utf8), Array(draft.utf8))
        XCTAssertEqual(try grid(in: view).drawSize.width, oldWidth)
        // Let any pre-composition debounce expire while marked text is still
        // present; committing must schedule its own catch-up render.
        try await Task.sleep(for: .milliseconds(200))
        view.unmarkText()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(view.markedTextRange)
        let expected = try grid(in: editor(source: draft, width: 620).textView).drawSize
        XCTAssertEqual(try grid(in: view).drawSize, expected, "the deferred render must catch up after composition")
        XCTAssertEqual(Array(controller.source.utf8), Array(draft.utf8))
    }

    func testReadingPositionStaysAtTheSameParagraphAcrossWidthChanges() {
        let table = "| Details |\n| --- |\n| " + String(repeating: "Wrapping table text. ", count: 30) + "|\n\n"
        let source = table + (0..<80).map { index in
            "Paragraph \(index). " + String(repeating: "Readable prose follows the text column. ", count: 4)
        }.joined(separator: "\n\n")
        let controller = editor(source: source)
        let view = controller.textView
        let location = (source as NSString).range(of: "Paragraph 45.").location
        func lineY() -> CGFloat {
            view.layoutManager.ensureLayout(for: view.textContainer)
            let glyph = view.layoutManager.glyphIndexForCharacter(at: location)
            return view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + view
                .textContainerInset.top
        }
        view.contentOffset.y = lineY() - 20
        for width: CGFloat in [620, 280, 900, 390] {
            resize(view, width: width)
            XCTAssertEqual(
                lineY() - view.contentOffset.y,
                20,
                accuracy: 1,
                "resizing must keep the visible paragraph instead of its old pixel offset"
            )
            XCTAssertEqual(view.selectedRange.location, 0, "reading position must be independent of the caret")
        }
    }
}

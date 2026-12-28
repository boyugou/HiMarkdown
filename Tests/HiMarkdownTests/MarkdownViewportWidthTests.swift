import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownViewportWidthTests: XCTestCase {
    private func editor(
        source: String = String(repeating: "A paragraph that wraps across the editor. ", count: 100),
        centered: Bool = false,
        lineWidth: Double = 720,
        renderScheduler: RenderScheduler = RenderScheduler()
    ) -> (window: NSWindow, container: MarkdownTextViewContainer) {
        let container = MarkdownTextViewContainer(renderScheduler: renderScheduler)
        container.scrollView.scrollerStyle = .legacy
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: lineWidth, centersTextColumn: centered, usesFullWidth: !centered
        ))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_200, height: 400),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        if let textContainer = container.textView.textContainer {
            container.textView.layoutManager?.ensureLayout(for: textContainer)
        }
        container.layoutSubtreeIfNeeded()
        return (window, container)
    }

    func testLegacyScrollerUsesOneWidthForTextAndRenderedBlocks() throws {
        for centered in [false, true] {
            let fixture = editor(centered: centered)
            let container = fixture.container
            let viewportWidth = container.scrollView.contentView.frame.width
            let textWidth = try XCTUnwrap(container.textView.textContainer).size.width
            XCTAssertLessThan(viewportWidth, container.bounds.width, "the legacy scroller must take real space")
            XCTAssertEqual(container.currentTextColumnWidth(), textWidth, accuracy: 0.5)
            XCTAssertEqual(try XCTUnwrap(container.lastRenderedSnapshot).width, textWidth, accuracy: 0.5)
            XCTAssertEqual(textWidth, container.textColumnWidth(for: viewportWidth), accuracy: 0.5)
        }
    }

    func testLegacyScrollerMagnificationPreservesTheOriginalWrapWidth() throws {
        let fixture = editor()
        let container = fixture.container
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        let width = textContainer.size.width
        let inset = container.textView.textContainerInset
        let layout = try XCTUnwrap(container.textView.layoutManager)
        let naturalHeight = layout.usedRect(for: textContainer).height
        for zoom in [1.005, 1.1, 2.0, 3.0, 1.008, 1.0] {
            container.scrollView.setMagnification(zoom, centeredAt: .zero)
            container.layoutSubtreeIfNeeded()
            container.applyMarkdownRendering(preservingSelection: true)
            layout.ensureLayout(for: textContainer)
            XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5, "zoom \(zoom) must not rewrap")
            XCTAssertEqual(layout.usedRect(for: textContainer).height, naturalHeight, accuracy: 0.5)
            XCTAssertEqual(container.currentTextColumnWidth(), width, accuracy: 0.5, "blocks must use the pinned width")
            XCTAssertEqual(container.textView.textContainerInset, inset)
        }
        XCTAssertTrue(textContainer.widthTracksTextView)
    }

    func testTableGridFitsTheActualTextColumnWithLegacyScrollers() throws {
        let source = "Intro.\n\n| Name | Value |\n| --- | --- |\n| Alpha | Beta |\n\nAfter."
        for centered in [false, true] {
            let fixture = editor(source: source, centered: centered)
            let container = fixture.container
            let tableStart = (source as NSString).range(of: "| Name").location
            let grid = try XCTUnwrap(container.textView.attributedString().attribute(
                .hiMarkdownBlockImageGlyph, at: tableStart, effectiveRange: nil
            ) as? MarkdownBlockImageGlyph)
            let width = try XCTUnwrap(container.textView.textContainer).size.width
            XCTAssertLessThanOrEqual(grid.drawSize.width, width)
            XCTAssertGreaterThan(grid.drawSize.width, width * 0.9)
            XCTAssertEqual(Array(container.textView.string.utf8), Array(source.utf8))
        }
    }

    func testMagnifiedCanvasCanPanToItsRightEdgeAndKeepsTheZoomAnchor() {
        let fixture = editor()
        let container = fixture.container
        let naturalViewport = container.scrollView.contentView.frame.width
        let anchor = NSPoint(x: naturalViewport * 0.6, y: 50)
        let screenPoint = container.textView.convert(anchor, to: container)
        container.scrollView.setMagnification(2.0, centeredAt: anchor)
        container.layoutSubtreeIfNeeded()
        let clip = container.scrollView.contentView
        XCTAssertGreaterThanOrEqual(container.textView.frame.width, naturalViewport)
        let rightEdge = naturalViewport - clip.bounds.width
        let requested = NSRect(x: rightEdge, y: clip.bounds.minY, width: clip.bounds.width, height: clip.bounds.height)
        XCTAssertEqual(
            clip.constrainBoundsRect(requested).minX,
            rightEdge,
            accuracy: 0.5,
            "the magnified right side must remain reachable by panning"
        )
        let zoomedPoint = container.textView.convert(anchor, to: container)
        XCTAssertEqual(
            zoomedPoint.x,
            screenPoint.x,
            accuracy: 0.5,
            "the content under the zoom anchor must stay in place"
        )
        XCTAssertEqual(zoomedPoint.y, screenPoint.y, accuracy: 0.5)
        clip.scroll(to: requested.origin)
        container.scrollView.reflectScrolledClipView(clip)
        XCTAssertEqual(clip.bounds.minX, rightEdge, accuracy: 0.5)
    }

    func testMagnificationPropertyRestoresNormalSizingAcrossZoomCycles() throws {
        let fixture = editor(centered: true)
        let container = fixture.container
        let view = container.textView
        let textContainer = try XCTUnwrap(view.textContainer)
        let width = textContainer.size.width
        let minimumWidth = view.minSize.width
        let maximumWidth = view.maxSize.width
        let resizing = view.autoresizingMask
        for _ in 0..<3 {
            container.scrollView.magnification = 2
            XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
            XCTAssertEqual(view.frame.width, container.scrollView.contentView.frame.width, accuracy: 0.5)
            container.scrollView.magnification = 1
            XCTAssertTrue(textContainer.widthTracksTextView)
            XCTAssertFalse(view.isHorizontallyResizable)
            XCTAssertEqual(view.autoresizingMask, resizing)
            XCTAssertEqual(view.minSize.width, minimumWidth)
            XCTAssertEqual(view.maxSize.width, maximumWidth)
            XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
        }
    }

    func testCancelledMagnificationRestoresWidthTracking() throws {
        let fixture = editor(centered: true)
        let container = fixture.container
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        // Native pinch/smart-zoom notification delivery is independent of the
        // public setters. A gesture can end without ever leaving the 1x floor.
        container.scrollView.allowsMagnification = true
        NotificationCenter.default.post(
            name: NSScrollView.willStartLiveMagnifyNotification,
            object: container.scrollView
        )
        XCTAssertFalse(textContainer.widthTracksTextView)
        NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: container.scrollView)
        XCTAssertTrue(textContainer.widthTracksTextView)
        container.setFrameSize(NSSize(width: 1_000, height: 400))
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        XCTAssertEqual(
            textContainer.size.width,
            container.textColumnWidth(for: container.scrollView.contentView.frame.width),
            accuracy: 0.5
        )
    }

    func testTextOutgrowingTheWindowDuringMagnificationDoesNotChangeTheLayout() throws {
        let fixture = editor(
            source: String(repeating: "A short paragraph.\n\n", count: 5),
            centered: true
        )
        let container = fixture.container
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        let width = textContainer.size.width
        let viewportWidth = container.scrollView.contentView.frame.width
        let inset = container.textView.textContainerInset
        XCTAssertLessThan(viewportWidth, container.bounds.width)
        container.scrollView.setMagnification(2.0, centeredAt: .zero)
        container.layoutSubtreeIfNeeded()
        container.canvasMagnificationDidSettle(2.0)
        container.textView.layoutManager?.ensureLayout(for: textContainer)
        container.scrollView.reflectScrolledClipView(container.scrollView.contentView)
        XCTAssertEqual(container.scrollView.contentView.frame.width, viewportWidth, accuracy: 0.5)
        XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
        XCTAssertEqual(container.currentTextColumnWidth(), width, accuracy: 0.5)
        XCTAssertEqual(container.textView.textContainerInset, inset)

        container.scrollView.setMagnification(1.0, centeredAt: .zero)
        container.textView.layoutManager?.ensureLayout(for: textContainer)
        container.scrollView.reflectScrolledClipView(container.scrollView.contentView)
        container.layoutSubtreeIfNeeded()
        XCTAssertEqual(container.scrollView.contentView.frame.width, viewportWidth, accuracy: 0.5)
        XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
        XCTAssertEqual(container.textView.textContainerInset, inset)
    }

    func testChangingScrollerStyleKeepsAnOpenCellOnItsDisplayedGrid() async throws {
        let source = "| Name | Value |\n| --- | --- |\n" + String(repeating: "| One | Two |\n", count: 30)
        let fixture = editor(source: source, renderScheduler: RenderScheduler { _ in })
        let container = fixture.container
        container.scrollView.scrollerStyle = .overlay
        container.scrollView.tile()
        fixture.window.layoutIfNeeded()
        let view = container.textView
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: false,
            usesFullWidth: true
        ))
        container.applyMarkdownRendering(preservingSelection: true)
        let cell = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 3, displayColumn: 1))
        XCTAssertTrue(view.handleTableCellClick(at: NSPoint(x: cell.cellFrame.midX, y: cell.cellFrame.midY)))
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        let field = try XCTUnwrap(view.activeTableCellField)
        let input = try XCTUnwrap(field.currentEditor() as? NSTextView)
        input.insertText("Draft", replacementRange: NSRange(location: 0, length: 3))
        let selection = input.selectedRange()
        for style: NSScroller.Style in [.legacy, .overlay] {
            container.scrollView.scrollerStyle = style
            container.scrollView.tile()
            fixture.window.layoutIfNeeded()
            let live = try XCTUnwrap(view.makeTableCellContext(carrierLocation: 0, displayRow: 3, displayColumn: 1))
            if style == .legacy { XCTAssertNotEqual(live.cellFrame, cell.cellFrame) }
            XCTAssertEqual(field.frame, live.cellFrame)
            XCTAssertEqual(input.selectedRange(), selection)
            XCTAssertEqual(input.string, "Draft")
            XCTAssertEqual(view.string, source)
        }
    }

    func testScrollerStyleChangesRefreshCenteredLayoutWithoutAnEdit() throws {
        var scheduledRender: (() -> Void)?
        // The column is as wide as the window allows, so the scroller takes room from it.
        let fixture = editor(
            centered: true, lineWidth: 1_200, renderScheduler: RenderScheduler { scheduledRender = $0 }
        )
        let container = fixture.container
        for style: NSScroller.Style in [.overlay, .legacy, .overlay] {
            scheduledRender = nil
            container.scrollView.scrollerStyle = style
            container.layoutSubtreeIfNeeded()
            let expected = container.textColumnWidth(for: container.scrollView.contentView.frame.width)
            XCTAssertEqual(container.scrollView.scrollerStyle, style)
            XCTAssertNotEqual(try XCTUnwrap(container.lastRenderedSnapshot).width, expected)
            // Drain the render requested by this geometry change before AppKit
            // can deliver a different system scroller preference on the next turn.
            try XCTUnwrap(scheduledRender)()
            XCTAssertEqual(try XCTUnwrap(container.lastRenderedSnapshot).width, expected, accuracy: 0.5)
            XCTAssertEqual(try XCTUnwrap(container.textView.textContainer).size.width, expected, accuracy: 0.5)
        }
    }

    func testResizeWhileMagnifiedKeepsLayoutUntilReturningToNaturalScale() throws {
        for (resizeBeforeZoom, resetDuringResize) in [(false, false), (false, true), (true, false), (true, true)] {
            let fixture = editor(centered: true)
            let container = fixture.container
            let textContainer = try XCTUnwrap(container.textView.textContainer)
            let width = textContainer.size.width
            let inset = container.textView.textContainerInset
            func resize() {
                container.setFrameSize(NSSize(width: 1_000, height: 400))
                container.layoutSubtreeIfNeeded()
            }
            if resizeBeforeZoom { resize() }
            container.scrollView.setMagnification(2.0, centeredAt: .zero)
            if !resizeBeforeZoom { resize() }
            XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
            XCTAssertEqual(container.textView.textContainerInset, inset)
            if resetDuringResize { container.scrollView.setMagnification(1.0, centeredAt: .zero) }
            container.finalizeDeferredWidthTracking()
            if !resetDuringResize {
                XCTAssertEqual(textContainer.size.width, width, accuracy: 0.5)
                container.scrollView.setMagnification(1.0, centeredAt: .zero)
            }
            container.layoutSubtreeIfNeeded()
            let expected = container.textColumnWidth(for: container.scrollView.contentView.frame.width)
            XCTAssertTrue(textContainer.widthTracksTextView)
            XCTAssertEqual(textContainer.size.width, expected, accuracy: 0.5)
            XCTAssertEqual(container.currentTextColumnWidth(), expected, accuracy: 0.5)
        }
    }
}

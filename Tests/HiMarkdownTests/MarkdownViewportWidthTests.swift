import AppKit
import XCTest
@testable import HiMarkdown

@MainActor
final class MarkdownViewportWidthTests: XCTestCase {
    private func editor(
        source: String = String(repeating: "A paragraph that wraps across the editor. ", count: 100),
        centered: Bool = false,
        autohides: Bool = false
    ) -> (window: NSWindow, container: MarkdownTextViewContainer) {
        let container = MarkdownTextViewContainer()
        container.scrollView.scrollerStyle = .legacy
        container.scrollView.autohidesScrollers = autohides
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720, centersTextColumn: centered, usesFullWidth: !centered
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
        XCTAssertEqual(clip.constrainBoundsRect(requested).minX, rightEdge, accuracy: 0.5,
                       "the magnified right side must remain reachable by panning")
        let zoomedPoint = container.textView.convert(anchor, to: container)
        XCTAssertEqual(zoomedPoint.x, screenPoint.x, accuracy: 0.5,
                       "the content under the zoom anchor must stay in place")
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
        NotificationCenter.default.post(name: NSScrollView.willStartLiveMagnifyNotification, object: container.scrollView)
        XCTAssertFalse(textContainer.widthTracksTextView)
        NotificationCenter.default.post(name: NSScrollView.didEndLiveMagnifyNotification, object: container.scrollView)
        XCTAssertTrue(textContainer.widthTracksTextView)
        container.setFrameSize(NSSize(width: 1_000, height: 400))
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        XCTAssertEqual(textContainer.size.width,
                       container.textColumnWidth(for: container.scrollView.contentView.frame.width), accuracy: 0.5)
    }

    func testScrollerAppearingDuringMagnificationDoesNotChangeTheLayout() throws {
        let fixture = editor(source: String(repeating: "A short paragraph.\n\n", count: 5), centered: true, autohides: true)
        let container = fixture.container
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        let width = textContainer.size.width
        let viewportWidth = container.scrollView.contentView.frame.width
        let inset = container.textView.textContainerInset
        XCTAssertEqual(viewportWidth, container.bounds.width, accuracy: 0.5)
        container.scrollView.setMagnification(2.0, centeredAt: .zero)
        container.layoutSubtreeIfNeeded()
        container.canvasMagnificationDidSettle(2.0)
        container.textView.layoutManager?.ensureLayout(for: textContainer)
        container.scrollView.reflectScrolledClipView(container.scrollView.contentView)
        XCTAssertLessThan(container.scrollView.contentView.frame.width, viewportWidth)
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

    func testScrollerStyleChangesRefreshCenteredLayoutWithoutAnEdit() async throws {
        let fixture = editor(centered: true)
        let container = fixture.container
        // Drain the first-window render before changing style so it cannot
        // accidentally stand in for the scroller-change update being tested.
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
        for style: NSScroller.Style in [.overlay, .legacy, .overlay] {
            container.scrollView.scrollerStyle = style
            container.layoutSubtreeIfNeeded()
            let expected = container.textColumnWidth(for: container.scrollView.contentView.frame.width)
            // Wait for the scheduled render, not a fixed delay that races the
            // main queue when the full suite is also draining window work.
            for _ in 0..<100 {
                if let width = container.lastRenderedSnapshot?.width, abs(width - expected) <= 0.5 { break }
                try await Task.sleep(for: .milliseconds(10))
            }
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

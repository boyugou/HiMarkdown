import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownTextViewContainerResizeTests: XCTestCase {
    func testInitialSizingKeepsTextContainerWidthTrackingEnabled() {
        let container = MarkdownTextViewContainer()

        container.setFrameSize(NSSize(width: 900, height: 520))

        XCTAssertEqual(
            container.textView.textContainer?.widthTracksTextView,
            true,
            "initial window sizing must keep TextKit's text container tracking the text view; otherwise the first in-window render can lay out against a stale column until a later interaction forces relayout"
        )
    }

    func testPostLaunchResizeStillFreezesTextContainerWidthTemporarily() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.setFrameSize(NSSize(width: 900, height: 520))
        container.layoutSubtreeIfNeeded()

        container.setFrameSize(NSSize(width: 960, height: 520))

        XCTAssertEqual(
            container.textView.textContainer?.widthTracksTextView,
            false,
            "after the first displayed render, resize bursts should still freeze TextKit width tracking to avoid per-frame long-document relayout"
        )
    }

    func testPostLaunchResizeMarksOverlayDrawingAsDeferred() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.setFrameSize(NSSize(width: 900, height: 520))
        container.layoutSubtreeIfNeeded()

        container.setFrameSize(NSSize(width: 960, height: 520))

        XCTAssertTrue(
            container.isDeferringWidthTracking,
            "intermediate resize frames should skip geometry-driven overlay drawing while TextKit width tracking is frozen"
        )
    }

    func testPostLaunchResizeKeepsTextContainerInsetFrozenUntilFinalization() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.scrollView.scrollerStyle = .overlay
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.setFrameSize(NSSize(width: 1_200, height: 520))
        container.layoutSubtreeIfNeeded()
        let insetBeforeResize = container.textView.textContainerInset

        container.setFrameSize(NSSize(width: 1_500, height: 520))

        XCTAssertEqual(
            container.textView.textContainerInset,
            insetBeforeResize,
            "live resize should freeze the text-container inset as well as width tracking; updating it every frame still invalidates TextKit geometry"
        )

        container.finalizeDeferredWidthTracking()

        XCTAssertEqual(container.textView.textContainerInset.width, 244.68, accuracy: 0.01)
    }

    func testDeferredWidthTrackingFinalizationRestoresOverlayDrawing() {
        let container = MarkdownTextViewContainer()
        container.isDeferringWidthTracking = true
        container.textView.textContainer?.widthTracksTextView = false

        container.finalizeDeferredWidthTracking()

        XCTAssertFalse(container.isDeferringWidthTracking)
    }

    func testDeferredResizeDrawPathSkipsGeometryDrivenOverlays() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView.swift")
        let guardStart = try XCTUnwrap(source.range(of: "if markdownContainer?.isDeferringWidthTracking == true"))
        let guardEnd = try XCTUnwrap(source.range(of: "// Panels drawn here sit behind the glyphs"))
        let deferredDrawBody = source[guardStart.lowerBound..<guardEnd.lowerBound]

        XCTAssertTrue(deferredDrawBody.contains("super.draw(dirtyRect)"))
        XCTAssertFalse(deferredDrawBody.contains("drawCodeBlockPanels"))
        XCTAssertFalse(deferredDrawBody.contains("drawCodeBlockLineNumbers"))
        XCTAssertFalse(deferredDrawBody.contains("drawMathPreviews"))
        XCTAssertFalse(deferredDrawBody.contains("drawImagePreviews"))
    }

    func testBlockListOverlayDrawingScansOnlyVisibleOrderedBlocks() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextView+BlockListOverlays.swift")

        XCTAssertTrue(source.contains("markdownContainer?.lastRenderedReparseBlocks"))
        XCTAssertTrue(source.contains("MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks)"))
        XCTAssertTrue(
            source
                .contains("func visibleOverlayBlocks(in ctx: OverlayContext) -> ArraySlice<MarkdownBlock>?")
        )
        XCTAssertTrue(
            source
                .contains("firstOverlayBlockIndex(in: blocks, visibleLocation: ctx.visibleCharacterRange.location)")
        )
        XCTAssertTrue(source.contains("NSMaxRange(blocks[mid].sourceRange) < visibleLocation"))
        XCTAssertTrue(source.contains("if block.sourceRange.location > ctx.visibleCharacterRange.upperBound { break }"))
        XCTAssertTrue(source.contains("blockCanAffectOverlay(block, in: ctx)"))
        XCTAssertFalse(source.contains("markdownContainer?.lastRenderedDocument?.blocks else { return }"))
    }

    func testPostLaunchResizeDoesNotRenderMarkdownUntilWidthTrackingFinalizes() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.setFrameSize(NSSize(width: 900, height: 520))
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        let renderedBeforeResize = container.lastRenderedSnapshot

        container.setFrameSize(NSSize(width: 960, height: 520))

        XCTAssertEqual(
            container.lastRenderedSnapshot,
            renderedBeforeResize,
            "live resize should not run Markdown rendering at intermediate frame widths; expensive presentation work belongs in finalizeDeferredWidthTracking"
        )
    }

    func testPostLaunchResizeDefersTextContainerInsetUpdatesInSource() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer.swift")
        let setFrame = try XCTUnwrap(source.range(of: "override func setFrameSize"))
        let configure = try XCTUnwrap(source.range(of: "private func configureContainer()"))
        let body = source[setFrame.lowerBound..<configure.lowerBound]
        let hasRenderedGuard = try XCTUnwrap(body.range(of: "guard hasRenderedInWindow else"))
        let firstSizingInsetUpdate = try XCTUnwrap(body.range(of: "updateTextContainerInset()"))
        let deferredFlag = try XCTUnwrap(body.range(of: "isDeferringWidthTracking = true"))

        XCTAssertLessThan(hasRenderedGuard.lowerBound, firstSizingInsetUpdate.lowerBound)
        XCTAssertLessThan(firstSizingInsetUpdate.lowerBound, deferredFlag.lowerBound)
        XCTAssertEqual(body.components(separatedBy: "updateTextContainerInset()").count - 1, 1)
    }

    func testResizeInvalidationStaysBoundedToVisibleEditorRect() throws {
        let resizeLayout = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+ResizeLayout.swift")
        let invalidatorStart = try XCTUnwrap(resizeLayout.range(of: "func invalidateVisibleEditorDisplay()"))
        let invalidatorBody = resizeLayout[invalidatorStart.lowerBound...]
        XCTAssertTrue(invalidatorBody.contains("textView.setNeedsDisplay(visibleRect)"))

        let containerSource = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer.swift")
        let setFrame = try XCTUnwrap(containerSource.range(of: "override func setFrameSize"))
        let configure = try XCTUnwrap(containerSource.range(of: "private func configureContainer()"))
        let setFrameBody = containerSource[setFrame.lowerBound..<configure.lowerBound]
        XCTAssertTrue(setFrameBody.contains("invalidateVisibleEditorDisplay()"))
        XCTAssertFalse(
            setFrameBody.contains("textView.needsDisplay = true"),
            "live resize should dirty only the visible editor rect; marking the whole document view dirty turns every window animation frame into a long-document repaint"
        )

        let finalizeStart = try XCTUnwrap(resizeLayout.range(of: "func finalizeDeferredWidthTracking()"))
        let forceLayoutStart = try XCTUnwrap(resizeLayout.range(of: "func forceVisibleTextLayout()"))
        let finalizeBody = resizeLayout[finalizeStart.lowerBound..<forceLayoutStart.lowerBound]
        XCTAssertTrue(finalizeBody.contains("invalidateVisibleEditorDisplay()"))
        XCTAssertFalse(finalizeBody.contains("textView.needsDisplay = true"))
    }

    func testCenteredResizeWithStableColumnWidthDoesNotCreateNewRenderSnapshot() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.textView.string = "# Stable Column\n\nBody text."
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.setFrameSize(NSSize(width: 2_600, height: 520))
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        let renderedBeforeResize = container.lastRenderedSnapshot

        container.setFrameSize(NSSize(width: 2_800, height: 520))
        container.finalizeDeferredWidthTracking()

        XCTAssertEqual(container.currentTextColumnWidth(), 1_240, accuracy: 0.01)
        XCTAssertEqual(
            container.lastRenderedSnapshot,
            renderedBeforeResize,
            "when centered mode has reached its maximum elastic column width, a wider window only repositions the column and must not be modeled as a Markdown render-width change"
        )
    }

    func testRenderSnapshotGateAvoidsEagerFullTextComparison() throws {
        let rendering = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+Rendering.swift")
        XCTAssertFalse(rendering.contains("snapshot != lastRenderedSnapshot"))
        XCTAssertTrue(rendering.contains("renderSnapshotChanged(snapshot, comparedTo: lastRenderedSnapshot)"))
        XCTAssertTrue(rendering.contains("lastRenderedTextVersion == textVersion"))
        XCTAssertFalse(rendering.contains("previous.text == textView.string"))
        XCTAssertTrue(rendering.contains("let renderWidth = currentTextColumnWidth()"))
        XCTAssertTrue(rendering.contains("width: renderWidth"))
        XCTAssertTrue(rendering.contains("let contentColumnWidth = snapshot.width"))
        XCTAssertFalse(rendering.contains("width: bounds.width,\n            activeRanges"))

        let snapshot = try readSourceFile("Sources/HiMarkdown/Editor/RenderSnapshot.swift")
        let widthComparison = try XCTUnwrap(snapshot.range(of: "lhs.width == rhs.width"))
        let textComparison = try XCTUnwrap(snapshot.range(of: "&& lhs.text.isLiterallyEqual(to: rhs.text)"))
        XCTAssertLessThan(widthComparison.lowerBound, textComparison.lowerBound)
    }

    func testPartialRenderApplicationAvoidsFullStorageStringComparison() throws {
        let application =
            try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderingApplication.swift")
        let windows = try readSourceFile("Sources/HiMarkdown/Editor/MarkdownTextViewContainer+RenderWindows.swift")

        XCTAssertFalse(application.contains("storage.string == attributed.string"))
        XCTAssertFalse(windows.contains("storage.string == "))
        XCTAssertTrue(windows.contains("textView.textStorage?.length == fullRange.length"))
    }

    func testPostLaunchFullWidthResizeDefersTextContainerTrackingUntilResizeSettles() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: true
        ))
        container.setFrameSize(NSSize(width: 900, height: 520))
        container.layoutSubtreeIfNeeded()

        container.setFrameSize(NSSize(width: 960, height: 520))

        XCTAssertEqual(
            container.textView.textContainer?.widthTracksTextView,
            false,
            "full-width editing changes the actual text column during window zoom/maximize, but TextKit should still defer rewrap until the resize burst settles so the animation stays smooth"
        )
    }

    func testPostLaunchNarrowCenteredResizeDefersTextContainerTrackingUntilResizeSettles() {
        let editor = makeMarkdownTextViewFocusedEditor()
        let container = editor.container
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.setFrameSize(NSSize(width: 760, height: 520))
        container.layoutSubtreeIfNeeded()

        container.setFrameSize(NSSize(width: 700, height: 520))

        XCTAssertEqual(
            container.textView.textContainer?.widthTracksTextView,
            false,
            "below the preferred writing-column width, centered mode changes the actual text column, but the relayout should still be deferred until the resize burst settles"
        )
    }

    func testDeferredWidthTrackingFinalizationRestoresFinalColumnLayout() {
        let container = MarkdownTextViewContainer()
        container.setFrameSize(NSSize(width: 1_200, height: 520))
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.textView.textContainer?.widthTracksTextView = false
        container.textView.textContainerInset = NSSize(width: 44, height: 36)

        container.finalizeDeferredWidthTracking()

        XCTAssertEqual(container.textView.textContainer?.widthTracksTextView, true)
        XCTAssertEqual(container.textView.textContainerInset.width, 157.68, accuracy: 0.01)
        XCTAssertEqual(container.textView.textContainerInset.height, 36, accuracy: 0.01)
    }

    func testDeferredWidthTrackingFinalizationKeepsFullWidthInset() {
        let container = MarkdownTextViewContainer()
        container.setFrameSize(NSSize(width: 1_200, height: 520))
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: true
        ))
        container.textView.textContainer?.widthTracksTextView = false
        container.textView.textContainerInset = NSSize(width: 240, height: 36)

        container.finalizeDeferredWidthTracking()

        XCTAssertEqual(container.textView.textContainer?.widthTracksTextView, true)
        XCTAssertEqual(
            container.textView.textContainerInset.width,
            MarkdownTextViewContainer.defaultTextInset.width,
            accuracy: 0.01
        )
        XCTAssertEqual(
            container.textView.textContainerInset.height,
            MarkdownTextViewContainer.defaultTextInset.height,
            accuracy: 0.01
        )
    }

    func testDeferredResizeRewrapsTextWhenTheInsetStaysTheSame() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let container = host.container
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: true
        ))
        container.setFrameSize(NSSize(width: 380, height: 480))
        container.layoutSubtreeIfNeeded()
        container.finalizeDeferredWidthTracking()
        let textContainer = try XCTUnwrap(container.textView.textContainer)
        let narrowWidth = textContainer.size.width
        let inset = container.textView.textContainerInset

        container.setFrameSize(NSSize(width: 640, height: 480))
        container.layoutSubtreeIfNeeded()
        XCTAssertTrue(container.isDeferringWidthTracking)
        XCTAssertEqual(textContainer.size.width, narrowWidth, accuracy: 1)
        container.finalizeDeferredWidthTracking()

        XCTAssertEqual(container.textView.textContainerInset, inset)
        XCTAssertGreaterThan(textContainer.size.width, narrowWidth)
        XCTAssertEqual(textContainer.size.width, container.currentTextColumnWidth(), accuracy: 1)
    }

    func testVisibleLayoutRectUsesTextContainerCoordinates() {
        let container = MarkdownTextViewContainer()
        container.setFrameSize(NSSize(width: 1_200, height: 520))
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: 720,
            centersTextColumn: true,
            usesFullWidth: false
        ))
        container.layoutSubtreeIfNeeded()

        let inset = container.textView.textContainerInset
        let columnWidth = container.textColumnWidth(for: 1_200)

        let rect = container.visibleTextContainerRect(for: NSRect(
            x: inset.width,
            y: inset.height,
            width: columnWidth,
            height: 400
        ))

        XCTAssertEqual(rect.origin.x, 0, accuracy: 1.0)
        XCTAssertEqual(rect.origin.y, 0, accuracy: 0.01)
        XCTAssertEqual(rect.width, columnWidth, accuracy: 0.01)
        XCTAssertEqual(rect.height, 400, accuracy: 0.01)
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Scroll-position behaviors that need a real window with a scrollable (taller
/// than the viewport) document: structural edits must not yank the viewport,
/// and outline navigation should anchor its target near the top.
final class MarkdownTextViewContainerScrollTests: XCTestCase {
    /// Builds a container in a real window with a tall document so the scroll
    /// view actually scrolls, lays it out, and returns it ready for assertions.
    @MainActor
    private func scrollableEditor(_ source: String, windowHeight: CGFloat = 240) -> MarkdownTextViewContainer {
        let container = MarkdownTextViewContainer()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: windowHeight),
            styleMask: [.titled], backing: .buffered, defer: false
        )
        window.contentView = container
        // The system picks the scroller style from the attached pointing devices, and AppKit
        // reports the overlay style until the run loop first turns. A legacy scroller takes
        // its thickness from the clip view, which shifts every width these tests compare.
        container.scrollView.scrollerStyle = .overlay
        container.updateText(source)
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        if let tc = container.textView.textContainer {
            container.textView.layoutManager?.ensureLayout(for: tc)
        }
        container.layoutSubtreeIfNeeded()
        return container
    }

    @MainActor
    func testScrollViewEnablesCanvasMagnificationWithNaturalSizeFloor() {
        let container = scrollableEditor("# Title\n\nbody")
        let scrollView = container.scrollView
        // Pinch performs canvas magnification (inspect a region without
        // reflowing), distinct from font-size zoom; the floor is the natural 1.0
        // layout so a pinch-out never shrinks below it.
        XCTAssertEqual(scrollView.allowsMagnification, EditorPreferences.gestureZoom() && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        XCTAssertEqual(scrollView.minMagnification, 1.0, accuracy: 0.001)
        XCTAssertGreaterThan(scrollView.maxMagnification, 1.0)

        // setMagnification clamps to the configured floor.
        scrollView.setMagnification(0.5, centeredAt: .zero)
        XCTAssertEqual(scrollView.magnification, 1.0, accuracy: 0.001, "magnification cannot drop below the natural size")
    }

    @MainActor
    func testScrollViewIsLayerBackedForSmoothLiveMagnification() {
        // Without a layer, NSScrollView can't composite a live pinch as a scaled
        // texture and falls back to synchronous draw(_:) at every intermediate
        // magnification tick — visible as stutter, since this text view's draw
        // pass runs the full WYSIWYG overlay pipeline. See `configureScrollView`.
        let container = scrollableEditor("# Title\n\nbody")
        XCTAssertTrue(container.scrollView.wantsLayer,
                      "the scroll view must be layer-backed for the live pinch to use the compositor's cheap scale path")
    }

    @MainActor
    func testCanvasMagnificationPinsTextContainerWidthAgainstReflow() {
        // NSScrollView's magnify machinery shrinks the clip view's *bounds* (the
        // visible logical area) as magnification increases -- indistinguishable,
        // from the perspective of the text view's `isHorizontallyResizable =
        // false` + `widthTracksTextView` configuration, from the window actually
        // getting narrower. Left unchecked, that reflows the whole document on
        // nearly every magnification tick (a scripted magnification-ramp probe
        // measured the text container's width tracking the clip view's shrinking
        // bounds on over half a 1.0-to-3.0 ramp's steps). Canvas magnification is
        // defined (see `magnify(with:)`) to scale the rendered surface WITHOUT
        // reflowing the text, so the container's wrap width must stay pinned at
        // the natural, unmagnified column width for as long as the canvas stays
        // magnified. See `syncTextContainerWidthToMagnification`.
        let container = scrollableEditor("# Title\n\n" + String(repeating: "word ", count: 200))
        let scrollView = container.scrollView
        let textView = container.textView
        guard let naturalWidth = textView.textContainer?.size.width, naturalWidth > 0 else {
            return XCTFail("text container has no width")
        }

        let center = NSPoint(x: scrollView.bounds.midX, y: scrollView.bounds.midY)
        var magnification = 1.1
        while magnification <= 3.0 {
            scrollView.setMagnification(magnification, centeredAt: center)
            container.layoutSubtreeIfNeeded()
            XCTAssertEqual(textView.textContainer?.size.width ?? -1, naturalWidth, accuracy: 0.5,
                           "canvas magnification must not reflow the text container's wrap width (mag=\(magnification))")
            magnification += 0.3
        }

        // Zooming back to the natural floor restores normal width tracking, so
        // an ordinary window/pane resize afterward still rewraps as expected.
        scrollView.setMagnification(1.0, centeredAt: center)
        container.layoutSubtreeIfNeeded()
        XCTAssertTrue(textView.textContainer?.widthTracksTextView ?? false,
                      "returning to the natural 1.0 floor must restore automatic width tracking")
    }

    @MainActor
    func testGestureZoomPreferenceGatesCanvasMagnification() {
        let defaults = UserDefaults.standard
        let key = EditorPreferences.gestureZoomKey
        let original = defaults.object(forKey: key)
        defer {
            if let original { defaults.set(original, forKey: key) } else { defaults.removeObject(forKey: key) }
        }

        defaults.set(false, forKey: key)
        XCTAssertFalse(scrollableEditor("# Off").scrollView.allowsMagnification,
                       "with pinch zoom disabled the scroll view must not magnify")

        defaults.set(true, forKey: key)
        XCTAssertEqual(scrollableEditor("# On").scrollView.allowsMagnification,
                       !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    @MainActor
    func testReduceMotionSuppressesCanvasMagnificationEvenWhenGestureZoomIsOn() {
        // Canvas magnification is an interaction-triggered scale animation whose
        // live ramp and settle snap-back are NSScrollView's own (no
        // app-controlled NSAnimationContext to make instant), so honoring Reduce
        // Motion means suppressing the gesture rather than speeding an animation
        // the app never drives. The decision lives in
        // `canvasMagnificationAllowed(reduceMotion:)` so it is testable without
        // toggling the real system setting; both `configureScrollView` and
        // `magnify(with:)` route their `allowsMagnification` through it.
        let defaults = UserDefaults.standard
        let key = EditorPreferences.gestureZoomKey
        let original = defaults.object(forKey: key)
        defer {
            if let original { defaults.set(original, forKey: key) } else { defaults.removeObject(forKey: key) }
        }

        defaults.set(true, forKey: key)
        XCTAssertFalse(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: true),
            "Reduce Motion must suppress canvas magnification even with the gesture-zoom preference on"
        )
        XCTAssertTrue(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: false),
            "with Reduce Motion off and the preference on, canvas magnification is allowed"
        )

        defaults.set(false, forKey: key)
        XCTAssertFalse(
            MarkdownTextView.canvasMagnificationAllowed(reduceMotion: false),
            "the gesture-zoom preference still gates magnification independent of Reduce Motion"
        )
    }

    @MainActor
    func testCanvasMagnificationSurvivesTheSettleReRender() {
        // A pinch ends by re-rasterizing bitmap blocks (tables) at the settled
        // magnification (`canvasMagnificationDidSettle`), which mutates
        // `renderSettings` and re-applies the whole rendering. That re-render must
        // NOT reset the scroll view's magnification — otherwise a pinch-zoom snaps
        // back to 1.0 the instant the fingers lift.
        let container = scrollableEditor("# Title\n\n| A | B |\n|---|---|\n| 1 | 2 |\n")
        let scrollView = container.scrollView

        scrollView.setMagnification(2.0, centeredAt: .zero)
        XCTAssertEqual(scrollView.magnification, 2.0, accuracy: 0.001, "precondition: zoomed in")

        container.canvasMagnificationDidSettle(scrollView.magnification)

        XCTAssertEqual(scrollView.magnification, 2.0, accuracy: 0.001,
                       "the settle re-render must preserve the canvas magnification, not snap back to 1.0")
    }

    @MainActor
    func testTogglingACheckboxWhileCanvasMagnifiedDoesNotCollapseOrGrowUnbounded() {
        // User-reported (#7/#8): after a trackpad pinch-zoom, toggling a
        // checkbox collapsed the document to raw source, and an edit could
        // make the right side grow unbounded. `isCanvasMagnified` forces the
        // full (non-incremental, non-windowed) parse+apply path for exactly
        // this reason (see its doc comment) — this pins that mitigation
        // against the actual reported repro: magnify, then toggle a checkbox.
        let source = "# Title\n\nSome body text.\n\n- [ ] A task to toggle"
        let container = scrollableEditor(source)
        let scrollView = container.scrollView
        let textView = container.textView
        guard let naturalWidth = textView.textContainer?.size.width, naturalWidth > 0 else {
            return XCTFail("text container has no width")
        }

        scrollView.setMagnification(2.0, centeredAt: .zero)
        container.syncTextContainerWidthToMagnification()
        XCTAssertTrue(container.isCanvasMagnified, "precondition: canvas is magnified")

        let checkbox = (source as NSString).range(of: "[ ]")
        XCTAssertTrue(container.toggleTaskListCompletion(at: checkbox.location))
        container.layoutSubtreeIfNeeded()

        // Not "collapsed to raw source": the un-toggled heading/list markup
        // stays concealed (rendered), not exposed as literal `#`/`-` text —
        // Source Code Mode is the only path that should ever show raw syntax.
        XCTAssertFalse(container.sourceCodeMode, "toggling a checkbox must not flip the document into source mode")
        let rendered = textView.attributedString()
        var sawConcealedHeadingMarkup = false
        rendered.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            if range.length > 0, (value as? NSColor) == .clear { sawConcealedHeadingMarkup = true }
        }
        XCTAssertTrue(sawConcealedHeadingMarkup, "heading/list markup must still be concealed, not reverted to raw source")

        // Not "runaway container width": still pinned to the natural column
        // width while the canvas stays magnified, not tracking the magnified
        // clip view's bounds (which would grow or shrink it away from natural).
        XCTAssertEqual(textView.textContainer?.size.width ?? -1, naturalWidth, accuracy: 0.5,
                       "an edit while magnified must not let the text container width drift from natural")
        XCTAssertTrue(textView.string.contains("[x]"), "the checkbox still toggled")
    }

    @MainActor
    func testTogglingABottomCheckboxKeepsTheScrollPosition() {
        let body = (1...60).map { "Line \($0)." }.joined(separator: "\n\n")
        let source = "# Top\n\n\(body)\n\n- [ ] A task near the bottom"
        let container = scrollableEditor(source)
        let textView = container.textView
        let scrollView = container.scrollView

        // Scroll to the bottom, where the task lives.
        let maxY = max(0, textView.bounds.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        let originBefore = scrollView.contentView.bounds.origin

        let checkbox = (source as NSString).range(of: "[ ]")
        XCTAssertTrue(container.toggleTaskListCompletion(at: checkbox.location))

        let originAfter = scrollView.contentView.bounds.origin
        XCTAssertEqual(originAfter.y, originBefore.y, accuracy: 1.0,
                       "toggling a checkbox must not scroll the editor away from where the user was looking")
        XCTAssertTrue(textView.string.contains("[x]"), "the checkbox still toggled")
    }

    @MainActor
    func testOutlineScrollAnchorsTargetHeadingNearTheTop() {
        let before = (1...25).map { "Intro line \($0)." }.joined(separator: "\n\n")
        let after = (1...60).map { "Body line \($0)." }.joined(separator: "\n\n")
        // Target heading sits mid-document with ample content after it, so the
        // scroll range allows anchoring it near the top (not clamped at the end).
        let source = "# Intro\n\n\(before)\n\n## Middle Section\n\n\(after)"
        let container = scrollableEditor(source)
        let textView = container.textView
        let scrollView = container.scrollView

        let headingRange = (source as NSString).range(of: "## Middle Section")
        container.scrollToRange(headingRange, placeCaretPastRange: true, anchorNearTop: true)

        guard let lm = textView.layoutManager, let tc = textView.textContainer else {
            return XCTFail("layout unavailable")
        }
        let glyphs = lm.glyphRange(forCharacterRange: headingRange, actualCharacterRange: nil)
        var rect = lm.boundingRect(forGlyphRange: glyphs, in: tc)
        rect.origin.y += textView.textContainerOrigin.y
        let visible = scrollView.contentView.bounds
        let offsetFromTop = rect.minY - visible.minY
        XCTAssertGreaterThanOrEqual(offsetFromTop, 0, "heading must be at or below the viewport top")
        XCTAssertLessThan(offsetFromTop, 80, "heading should be anchored near the top, not deep in the viewport")
    }
}

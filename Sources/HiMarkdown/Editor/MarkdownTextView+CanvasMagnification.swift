import AppKit

extension MarkdownTextView {
    /// Trackpad pinch performs canvas magnification: it scales the rendered
    /// surface around the gesture's focal point so the reader can inspect a
    /// region (a dense diagram, a wide figure) WITHOUT reflowing the text. The
    /// scroll view clamps to `[minMagnification, maxMagnification]` (floor 1.0),
    /// so a pinch-out only returns to the natural layout, never shrinks below it.
    /// Font-size zoom — which changes the reading size and re-wraps — stays on
    /// the explicit controls (⌘=/⌘-/menu) and ⌘-scroll (`scrollWheel`).
    ///
    /// The live pinch is driven by `NSScrollView`'s own magnification (via
    /// `super`), not by per-event `setMagnification`: the scroll view's gesture
    /// tracking runs in parallel with this responder, so manually accumulating
    /// magnification fought it and the scroll view's value won on release —
    /// snapping the zoom back the instant the fingers lifted. The gate toggles
    /// `allowsMagnification`, kept in sync here so a settings or accessibility
    /// change takes effect on the next gesture. Re-rasterization at the settled
    /// zoom is hooked from `NSScrollView.didEndLiveMagnify` (see
    /// `configureScrollView`).
    override func magnify(with event: NSEvent) {
        enclosingScrollView?.allowsMagnification = MarkdownTextView.canvasMagnificationAllowed()
        super.magnify(with: event)
    }

    /// Whether a trackpad pinch may magnify the canvas. Gated on the gesture-zoom
    /// preference AND on Reduce Motion being off: canvas magnification is a
    /// user-interaction scale animation whose live ramp and settle snap-back are
    /// `NSScrollView`'s own (there is no app-controlled `NSAnimationContext` to
    /// make instant), so honoring Reduce Motion means suppressing the gesture
    /// entirely rather than speeding an animation the app never drives. Font-size
    /// zoom (⌘=/⌘-/⌘-scroll) stays available as the non-motion way to enlarge
    /// content, so nothing essential is lost. Read at point of use, matching the
    /// project's other Reduce Motion gates (no live-toggle observer).
    static func canvasMagnificationAllowed(
        reduceMotion: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    ) -> Bool {
        EditorPreferences.gestureZoom() && !reduceMotion
    }
}

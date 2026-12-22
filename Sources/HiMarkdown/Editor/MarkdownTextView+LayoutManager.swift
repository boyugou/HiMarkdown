import AppKit

extension MarkdownTextView {
    /// Whether the TextKit 1 layout manager lays out only what is asked for. Benchmarks and layout
    /// probes flip it to measure the mode's cost; the app never changes it.
    static var usesNonContiguousLayout = true

    /// The editor is built on TextKit 2 objects, but its overlay drawing reads glyph geometry, so the
    /// first access of `layoutManager` switches the view to TextKit 1 for good. A contiguous
    /// TextKit 1 layout manager lays out every character before a queried location, so a rect
    /// query far from the last edit costs the whole gap (about 1.5 s across 1 MB of text).
    /// Non-contiguous layout lays out only what is asked for. Every access goes through here, so the
    /// setting is in place the moment TextKit 1 is instantiated.
    ///
    /// Layout managers share one typesetter by default, and it keeps positions from its last text.
    /// With two documents open, an edit near the end of one could read past the end of its text and
    /// crash, when a letter there has more than one glyph, as in Arabic. Each editor has its own.
    override var layoutManager: NSLayoutManager? {
        let manager = super.layoutManager
        if let manager, manager.allowsNonContiguousLayout != Self.usesNonContiguousLayout {
            manager.allowsNonContiguousLayout = Self.usesNonContiguousLayout
            manager.typesetter = NSATSTypesetter()
        }
        return manager
    }
}

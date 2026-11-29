import AppKit
import EditorKit

/// VoiceOver's rotor lets a user jump between structural elements (headings,
/// links, misspelled words) without reading linearly. `NSTextView` supplies
/// the misspelled-words rotor on its own, but has no heading or link data to
/// offer — the renderer applies link color/underline directly rather than
/// `.link`, so even the built-in link rotor finds nothing. This adds both a
/// heading and a link rotor. Headings reuse the document's already-cached
/// outline (the same data backing the outline sidebar and the ⌥⌘↓/⌥⌘↑
/// jump-to-heading commands) and the same adjacent-heading predicate those
/// commands use, so the rotor and the keyboard shortcuts always agree on
/// "next"/"previous"; links walk `document.spans`' `.link` kinds via the
/// matching `adjacentLink` predicate. Both are navigation-only — VoiceOver
/// moves the caret; nothing here activates a link.
extension MarkdownTextView: NSAccessibilityCustomRotorItemSearchDelegate {
    override func accessibilityCustomRotors() -> [NSAccessibilityCustomRotor] {
        let headingRotor = NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: self)
        let linkRotor = NSAccessibilityCustomRotor(rotorType: .link, itemSearchDelegate: self)
        return super.accessibilityCustomRotors() + [headingRotor, linkRotor]
    }

    /// Returns a `targetRange` result and lets VoiceOver own the caret
    /// move/scroll itself — calling `scrollToRange` here too would race
    /// VoiceOver's own cursor management and risk double-announcing. This is
    /// pure navigation for both rotor kinds: the link rotor never opens the
    /// link (no `openLink(at:)`), it only positions the caret on it.
    ///
    /// `nonisolated` because `NSAccessibilityCustomRotorItemSearchDelegate`'s
    /// requirement isn't `@MainActor` in the AppKit overlay; AppKit's
    /// accessibility system calls this on the main thread (same as every
    /// other accessibility callback), so `MainActor.assumeIsolated` is safe.
    /// Only a Sendable `(NSRange, String)` crosses back out of the isolated
    /// closure — `NSAccessibilityCustomRotor.ItemResult` itself has no
    /// Sendable conformance, so it's built after returning to this
    /// `nonisolated` scope instead.
    nonisolated func rotor(
        _ rotor: NSAccessibilityCustomRotor,
        resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        // Read the (non-Sendable) search parameters here, before crossing
        // into the isolated closure, so only Sendable primitives are sent.
        let currentItemLocation = searchParameters.currentItem?.targetRange.location
        let forward = searchParameters.searchDirection == .next
        let rotorType = rotor.type
        let target: (range: NSRange, title: String)? = MainActor.assumeIsolated {
            let anchor = currentItemLocation ?? selectedRange().location
            switch rotorType {
            case .link:
                return linkRotorTarget(anchor: anchor, forward: forward)
            default:
                return headingRotorTarget(anchor: anchor, forward: forward)
            }
        }
        guard let target else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: self)
        result.targetRange = target.range
        result.customLabel = target.title
        return result
    }

    @MainActor
    private func headingRotorTarget(anchor: Int, forward: Bool) -> (range: NSRange, title: String)? {
        guard let items = markdownContainer?.currentOutlineItemsForNavigation(), !items.isEmpty,
              let heading = MarkdownOutline.adjacentHeading(in: items, anchorLocation: anchor, forward: forward) else {
            return nil
        }
        return (heading.sourceRange, heading.title)
    }

    @MainActor
    private func linkRotorTarget(anchor: Int, forward: Bool) -> (range: NSRange, title: String)? {
        // Computed fresh per query off the last rendered parse: this is a
        // user-initiated navigation path, not the per-keystroke render path,
        // so there is no cache to invalidate — mirrors the iOS heading rotor.
        guard let document = markdownContainer?.lastRenderedDocument else { return nil }
        let items = MarkdownOutline.linkItems(in: document)
        guard !items.isEmpty,
              let link = MarkdownOutline.adjacentLink(in: items, anchorLocation: anchor, forward: forward) else {
            return nil
        }
        return (link.contentRange, link.label)
    }
}

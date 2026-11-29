import UIKit
import EditorKit
import MarkdownCore

/// VoiceOver's rotor lets a user jump element-to-element by category. This adds
/// a "Headings" and a "Links" entry, reusing the same adjacency predicates
/// (`MarkdownOutline.adjacentHeading` / `adjacentLink`) the macOS
/// `NSAccessibilityCustomRotor` implementation and both platforms' keyboard
/// jump-to-heading commands share, so "next"/"previous" agree everywhere. The
/// link rotor exists because the renderer applies link color/underline
/// directly rather than `.link`, so `UITextView`'s built-in link rotor finds
/// nothing. `UITextView` has no override-point method the way `NSTextView`
/// does — this overrides the settable `accessibilityCustomRotors` property
/// instead, computing fresh on every VoiceOver query (mirrors the
/// `accessibilityCustomActions` override in
/// `MarkdownTextView+AccessibilityActions.swift`). Both rotors are
/// navigation-only: they position the caret and let VoiceOver announce; the
/// link rotor never opens the link.
extension MarkdownTextView {
    override var accessibilityCustomRotors: [UIAccessibilityCustomRotor]? {
        get {
            let headingRotor = UIAccessibilityCustomRotor(systemType: .heading) { [weak self] predicate in
                self?.headingRotorResult(for: predicate)
            }
            let linkRotor = UIAccessibilityCustomRotor(systemType: .link) { [weak self] predicate in
                self?.linkRotorResult(for: predicate)
            }
            return (super.accessibilityCustomRotors ?? []) + [headingRotor, linkRotor]
        }
        set { super.accessibilityCustomRotors = newValue }
    }

    private func headingRotorResult(
        for predicate: UIAccessibilityCustomRotorSearchPredicate
    ) -> UIAccessibilityCustomRotorItemResult? {
        let items = MarkdownOutline.items(for: text ?? "")
        guard !items.isEmpty else { return nil }

        let anchor = rotorAnchor(for: predicate)
        let forward = predicate.searchDirection == .next
        guard let heading = MarkdownOutline.adjacentHeading(in: items, anchorLocation: anchor, forward: forward),
              let targetRange = textRange(forSourceRange: heading.sourceRange) else {
            return nil
        }
        return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: targetRange)
    }

    private func linkRotorResult(
        for predicate: UIAccessibilityCustomRotorSearchPredicate
    ) -> UIAccessibilityCustomRotorItemResult? {
        let items = MarkdownOutline.linkItems(in: MarkdownParser().parse(text ?? ""))
        guard !items.isEmpty else { return nil }

        let anchor = rotorAnchor(for: predicate)
        let forward = predicate.searchDirection == .next
        guard let link = MarkdownOutline.adjacentLink(in: items, anchorLocation: anchor, forward: forward),
              let targetRange = textRange(forSourceRange: link.contentRange) else {
            return nil
        }
        return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: targetRange)
    }

    /// The source offset a rotor search should continue from: where the rotor
    /// last landed (`predicate.currentItem.targetRange`), or the caret on the
    /// first search.
    private func rotorAnchor(for predicate: UIAccessibilityCustomRotorSearchPredicate) -> Int {
        if let currentRange = predicate.currentItem.targetRange {
            return offset(from: beginningOfDocument, to: currentRange.start)
        }
        return selectedRange.location
    }

    private func textRange(forSourceRange range: NSRange) -> UITextRange? {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else {
            return nil
        }
        return textRange(from: start, to: end)
    }
}

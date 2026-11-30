import UIKit
import MarkdownCore

/// Rotor positions are the ranges returned to UIKit. In particular, the
/// visible label of a link starts after its opening markup.
struct DocumentRotorTargets {
    let headings: [NSRange]
    let links: [NSRange]

    init(_ parsed: MarkdownParseState) {
        headings = parsed.sourceOrderedBlocks.compactMap { block in
            guard case .heading = block.kind else { return nil }
            return block.contentRange.length > 0 ? block.contentRange : block.sourceRange
        }
        var ranges = Set<NSRange>()
        for spans in [parsed.sourceOrderedSpans, parsed.sourceOrderedNestedLinks] {
            for span in spans {
                guard case .link = span.kind else { continue }
                ranges.insert(span.contentRange.length > 0 ? span.contentRange : span.sourceRange)
            }
        }
        links = ranges.sorted { $0.location < $1.location }
    }

    static func adjacent(in ranges: [NSRange], to anchor: Int, forward: Bool) -> NSRange? {
        var low = 0
        var high = ranges.count
        while low < high {
            let mid = low + (high - low) / 2
            let location = ranges[mid].location
            if location < anchor || (forward && location == anchor) {
                low = mid + 1
            } else {
                high = mid
            }
        }
        let next = forward ? low : low - 1
        return ranges.indices.contains(next) ? ranges[next] : nil
    }
}

extension MarkdownTextView {
    override var accessibilityCustomRotors: [UIAccessibilityCustomRotor]? {
        get {
            let headings = UIAccessibilityCustomRotor(systemType: .heading) { [weak self] predicate in
                guard let self else { return nil }
                return rotorResult(in: parseCache.rotorTargets().headings, for: predicate)
            }
            let links = UIAccessibilityCustomRotor(systemType: .link) { [weak self] predicate in
                guard let self else { return nil }
                return rotorResult(in: parseCache.rotorTargets().links, for: predicate)
            }
            return (super.accessibilityCustomRotors ?? []) + [headings, links]
        }
        set { super.accessibilityCustomRotors = newValue }
    }

    private func rotorResult(in ranges: [NSRange], for predicate: UIAccessibilityCustomRotorSearchPredicate) -> UIAccessibilityCustomRotorItemResult? {
        let forward = predicate.searchDirection == .next
        let target: NSRange?
        if let item = predicate.currentItem as UIAccessibilityCustomRotorItemResult?, item.targetElement === self {
            // Continue strictly past the previous landing. Starting from the
            // editor itself includes a target beginning exactly at the caret.
            let anchor = item.targetRange.map { offset(from: beginningOfDocument, to: $0.start) }
                ?? selectedRange.location + (forward ? -1 : 1)
            target = DocumentRotorTargets.adjacent(in: ranges, to: anchor, forward: forward)
        } else {
            target = forward ? ranges.first : ranges.last
        }
        guard let target, let range = textRange(forSourceRange: target) else { return nil }
        return UIAccessibilityCustomRotorItemResult(targetElement: self, targetRange: range)
    }

    private func textRange(forSourceRange range: NSRange) -> UITextRange? {
        guard let start = position(from: beginningOfDocument, offset: range.location),
              let end = position(from: start, offset: range.length) else {
            return nil
        }
        return textRange(from: start, to: end)
    }
}

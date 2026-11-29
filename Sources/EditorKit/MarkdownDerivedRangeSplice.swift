import Foundation

/// Splices the sorted range lists that back the editor's per-render derived
/// state (spell-check code exclusions, math hit-test regions, fenced-code /
/// table / math block ranges, multi-line span ranges) after an incremental
/// edit, instead of recomputing them over the whole document.
///
/// The pattern mirrors `MarkdownParser.parseIncrementalWithSliceBlocks`: prior
/// ranges before the reparsed slice are kept verbatim, prior ranges after it
/// are shifted by the edit's length delta, and ranges inside the slice are
/// replaced by a fresh computation over the slice's blocks/spans. The prior
/// lists are in pre-edit coordinates; `windowRanges` and the result are in
/// post-edit coordinates.
public enum MarkdownDerivedRangeSplice {
    /// - Parameters:
    ///   - prior: the previous render's derived ranges, sorted ascending by
    ///     location, in pre-edit coordinates.
    ///   - windowRanges: derived ranges recomputed over the reparsed slice,
    ///     sorted ascending, in post-edit coordinates. Every entry lies within
    ///     `window`.
    ///   - window: the reparsed slice in post-edit coordinates (the same safe
    ///     range the parser spliced).
    ///   - lengthDelta: the edit's net length change (new length − prior
    ///     length). The slice's pre-edit upper bound is
    ///     `window.upperBound - lengthDelta`.
    ///   - coalesce: merge ranges adjacent or overlapping across a splice seam,
    ///     matching a coalesced cover (spell-check exclusions). Disjoint lists
    ///     (block ranges, math regions, multi-line spans) pass `false`.
    /// - Returns: the spliced ranges, or `nil` when a prior range straddles a
    ///   slice boundary — the splice cannot attribute such a range to the kept
    ///   prefix or the shifted suffix, so the caller must recompute in full.
    public static func splice(
        prior: [NSRange],
        windowRanges: [NSRange],
        window: NSRange,
        lengthDelta: Int,
        coalesce: Bool
    ) -> [NSRange]? {
        let lowBoundary = window.location
        let oldHighBoundary = window.location + window.length - lengthDelta

        var result: [NSRange] = []
        result.reserveCapacity(prior.count + windowRanges.count)

        for range in prior {
            let upper = range.location + range.length
            if upper <= lowBoundary {
                result.append(range) // prefix: entirely before the slice
            } else if range.location >= oldHighBoundary {
                continue // suffix: shifted below
            } else if range.location >= lowBoundary && upper <= oldHighBoundary {
                continue // inside the slice: replaced by windowRanges
            } else {
                return nil // straddles a boundary
            }
        }

        result.append(contentsOf: windowRanges)

        for range in prior where range.location >= oldHighBoundary {
            result.append(NSRange(location: range.location + lengthDelta, length: range.length))
        }

        return coalesce ? coalesced(result) : result
    }

    /// The elements of `sorted` (ascending by `range(_).location`) whose location
    /// lies within `window`. Returns nil if the element immediately before the
    /// slice, or the slice's last element, extends past a window boundary — a
    /// straddle the clean-partition precondition forbids.
    public static func windowSlice<Element>(
        _ sorted: [Element],
        window: NSRange,
        range: (Element) -> NSRange
    ) -> [Element]? {
        let low = window.location
        let high = window.location + window.length
        let lo = lowerBound(sorted, location: low, range: range)
        let hi = lowerBound(sorted, location: high, range: range)
        if lo > 0 {
            let prev = range(sorted[lo - 1])
            if prev.location + prev.length > low { return nil }
        }
        if hi > lo {
            let last = range(sorted[hi - 1])
            if last.location + last.length > high { return nil }
        }
        return Array(sorted[lo..<hi])
    }

    /// First index in `sorted` whose element location is >= `location`.
    private static func lowerBound<Element>(
        _ sorted: [Element],
        location: Int,
        range: (Element) -> NSRange
    ) -> Int {
        var low = 0
        var high = sorted.count
        while low < high {
            let mid = (low + high) / 2
            if range(sorted[mid]).location < location {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    /// Merges overlapping or adjacent ranges in a location-sorted list into a
    /// disjoint cover — the same rule `MarkdownSpellCheckExclusion` applies to a
    /// full recompute, so a spliced exclusion cover is byte-identical to one.
    public static func coalesced(_ ranges: [NSRange]) -> [NSRange] {
        var merged: [NSRange] = []
        for range in ranges where range.location != NSNotFound && range.length > 0 {
            guard let last = merged.last else {
                merged.append(range)
                continue
            }
            let lastEnd = last.location + last.length
            let rangeEnd = range.location + range.length
            if range.location <= lastEnd {
                merged[merged.count - 1] = NSRange(
                    location: last.location,
                    length: max(lastEnd, rangeEnd) - last.location
                )
            } else {
                merged.append(range)
            }
        }
        return merged
    }
}

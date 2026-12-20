import Foundation

extension MarkdownParser {
    func parseEmphasisDelimiterRuns(_ source: String, excluding ranges: [NSRange]) -> [MarkdownSpan] {
        EmphasisDelimiterRuns.parse(Array(source.utf16), excluding: ranges)
    }

    package static func emphasisFlanking(
        marker: UInt16, before: Unicode.Scalar?, after: Unicode.Scalar?
    ) -> (opens: Bool, closes: Bool) {
        EmphasisDelimiterRuns.flanking(marker: marker, before: before, after: after)
    }
}

/// Pairs complete delimiter runs, consuming an opener from its right edge and
/// a closer from its left. A run can close one span and open the next. Linked
/// indices and failed-search bounds keep adversarial unmatched runs linear.
private enum EmphasisDelimiterRuns {
    private struct Run {
        let marker: UInt16
        let originalLength: Int
        let canOpen: Bool
        let canClose: Bool
        var location: Int
        var length: Int
        var previous: Int
        var next: Int
    }

    private static let punctuation = CharacterSet.punctuationCharacters.union(.symbols)

    static func parse(_ units: [UInt16], excluding ranges: [NSRange]) -> [MarkdownSpan] {
        var result: [MarkdownSpan] = []
        var runs: [Run] = []
        let exclusions = ranges.sorted { $0.location < $1.location }
        var exclusion = 0
        var index = 0
        while index < units.count {
            let marker = units[index]
            if marker == 10 || marker == 13 || marker == 0x2028 || marker == 0x2029 {
                appendPairs(from: &runs, to: &result)
                runs.removeAll(keepingCapacity: true)
                index += 1
                continue
            }
            // Code and math bind before emphasis. Ignore their delimiter
            // characters while allowing a surrounding emphasis span to pair.
            while exclusion < exclusions.count, NSMaxRange(exclusions[exclusion]) <= index { exclusion += 1 }
            if exclusion < exclusions.count, exclusions[exclusion].location <= index {
                index += 1
                continue
            }
            if marker == 92, index + 1 < units.count,
               units[index + 1] == 42 || units[index + 1] == 95 || units[index + 1] == 92 {
                index += 2
                continue
            }
            guard marker == 42 || marker == 95 else { index += 1; continue }
            let start = index
            while index < units.count, units[index] == marker { index += 1 }
            let (canOpen, canClose) = flanking(
                marker: marker,
                before: scalar(before: start, in: units),
                after: scalar(at: index, in: units)
            )
            guard canOpen || canClose else { continue }
            runs.append(Run(
                marker: marker, originalLength: index - start, canOpen: canOpen, canClose: canClose,
                location: start, length: index - start, previous: runs.count - 1, next: runs.count + 1
            ))
        }
        appendPairs(from: &runs, to: &result)
        return result
    }

    static func flanking(
        marker: UInt16, before: Unicode.Scalar?, after: Unicode.Scalar?
    ) -> (opens: Bool, closes: Bool) {
        let before = classification(of: before)
        let after = classification(of: after)
        let left = !after.whitespace && (!after.punctuation || before.whitespace || before.punctuation)
        let right = !before.whitespace && (!before.punctuation || after.whitespace || after.punctuation)
        return (
            left && (marker == 42 || !right || before.punctuation),
            right && (marker == 42 || !left || after.punctuation)
        )
    }

    private static func appendPairs(from runs: inout [Run], to result: inout [MarkdownSpan]) {
        guard runs.count > 1 else { return }
        runs[runs.count - 1].next = -1
        // Each marker has six bounds: closer length modulo three, split by
        // whether it can also open. A failed search is never repeated.
        var lowerBounds = Array(repeating: -1, count: 12)
        var closer = 0
        while closer >= 0 {
            let close = runs[closer]
            guard close.canClose else { closer = close.next; continue }
            let key = (close.marker == 42 ? 0 : 6) + (close.canOpen ? 3 : 0) + close.originalLength % 3
            var opener = close.previous
            while opener > lowerBounds[key] {
                let open = runs[opener]
                let ambiguousTriple = (open.canClose || close.canOpen)
                    && (open.originalLength + close.originalLength) % 3 == 0
                    && (open.originalLength % 3 != 0 || close.originalLength % 3 != 0)
                if open.marker == close.marker, open.canOpen, !ambiguousTriple { break }
                opener = open.previous
            }
            guard opener > lowerBounds[key] else {
                lowerBounds[key] = close.previous
                if !close.canOpen { unlink(closer, in: &runs) }
                closer = close.next
                continue
            }

            let count = min(runs[opener].length, close.length) >= 2 ? 2 : 1
            let opening = runs[opener].location + runs[opener].length - count
            appendSpan(
                opening: opening, closing: close.location, count: count,
                combinesWithInnerStrong: runs[opener].originalLength >= 3 && close.originalLength >= 3,
                to: &result
            )
            runs[opener].length -= count
            runs[closer].location += count
            runs[closer].length -= count
            // Delimiters enclosed by the completed span cannot pair outside it.
            runs[opener].next = closer
            runs[closer].previous = opener
            if runs[opener].length == 0 { unlink(opener, in: &runs) }
            if runs[closer].length == 0 {
                unlink(closer, in: &runs)
                closer = close.next
            }
        }
    }

    private static func unlink(_ index: Int, in runs: inout [Run]) {
        let run = runs[index]
        if run.previous >= 0 { runs[run.previous].next = run.next }
        if run.next >= 0 { runs[run.next].previous = run.previous }
    }

    private static func appendSpan(
        opening: Int, closing: Int, count: Int, combinesWithInnerStrong: Bool, to result: inout [MarkdownSpan]
    ) {
        let content = NSRange(location: opening + count, length: closing - opening - count)
        if count == 1, combinesWithInnerStrong,
           let inner = result.last, inner.kind == .strong, inner.sourceRange == content {
            // The model represents a combined triple run with one span, while
            // retaining genuinely nested spans whose content ranges differ.
            result[result.count - 1] = MarkdownSpan(
                kind: .strongEmphasis,
                sourceRange: NSRange(location: opening, length: closing + 1 - opening),
                openingMarkupRange: NSRange(location: opening, length: 3),
                contentRange: inner.contentRange,
                closingMarkupRange: NSRange(location: closing - 2, length: 3)
            )
        } else {
            result.append(MarkdownSpan(
                kind: count == 2 ? .strong : .emphasis,
                sourceRange: NSRange(location: opening, length: closing + count - opening),
                openingMarkupRange: NSRange(location: opening, length: count),
                contentRange: content,
                closingMarkupRange: NSRange(location: closing, length: count)
            ))
        }
    }

    private static func classification(of scalar: Unicode.Scalar?) -> (whitespace: Bool, punctuation: Bool) {
        guard let scalar else { return (true, false) }
        let value = scalar.value
        if value < 128 {
            let space = value == 32 || (9...13).contains(value)
            let punct = (33...47).contains(value) || (58...64).contains(value)
                || (91...96).contains(value) || (123...126).contains(value)
            return (space, punct)
        }
        return (CharacterSet.whitespacesAndNewlines.contains(scalar), punctuation.contains(scalar))
    }

    private static func scalar(before index: Int, in units: [UInt16]) -> Unicode.Scalar? {
        guard index > 0 else { return nil }
        let location = index > 1 && (0xDC00...0xDFFF).contains(units[index - 1]) ? index - 2 : index - 1
        return scalar(at: location, in: units)
    }

    private static func scalar(at index: Int, in units: [UInt16]) -> Unicode.Scalar? {
        guard index < units.count else { return nil }
        let value = units[index]
        if (0xD800...0xDBFF).contains(value), index + 1 < units.count,
           (0xDC00...0xDFFF).contains(units[index + 1]) {
            return Unicode.Scalar(0x10000 + (UInt32(value) - 0xD800) * 0x400 + UInt32(units[index + 1]) - 0xDC00)
        }
        return Unicode.Scalar(value)
    }
}

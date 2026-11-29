import Foundation
import MarkdownCore

public struct MarkdownSelectionReplacementPlan {
    public let sourceRanges: [NSRange]
    public let replacementRanges: [NSRange]
    public let finalSelection: NSRange

    public init?(ranges: [NSRange], replacementLength: Int, sourceLength: Int) {
        let orderedRanges = ranges
            .filter { Self.isValidRange($0, sourceLength: sourceLength) }
            .sorted { $0.location < $1.location }

        guard orderedRanges.count == ranges.count,
              !Self.containsOverlappingRanges(orderedRanges),
              !orderedRanges.isEmpty else {
            return nil
        }

        var accumulatedDelta = 0
        var finalSelection = NSRange(
            location: orderedRanges[0].location + replacementLength,
            length: 0
        )

        for range in orderedRanges {
            finalSelection = NSRange(
                location: range.location + accumulatedDelta + replacementLength,
                length: 0
            )
            accumulatedDelta += replacementLength - range.length
        }

        self.sourceRanges = orderedRanges
        self.replacementRanges = orderedRanges.reversed()
        self.finalSelection = finalSelection
    }

    private static func isValidRange(_ range: NSRange, sourceLength: Int) -> Bool {
        MarkdownSelectionRangeValidator.isValid(range, sourceLength: sourceLength)
    }

    private static func containsOverlappingRanges(_ orderedRanges: [NSRange]) -> Bool {
        guard orderedRanges.count > 1 else {
            return false
        }

        for index in 1..<orderedRanges.count {
            if orderedRanges[index].location < orderedRanges[index - 1].location + orderedRanges[index - 1].length {
                return true
            }
        }

        return false
    }

    public func selectedText(in source: NSString) -> String? {
        // Join discontiguous fragments with a newline so a multi-range copy/cut
        // reads as separate pieces on the pasteboard, not one run-together string
        // (matching the copy-as-plain-text path). A single range is unaffected.
        let text = sourceRanges
            .filter { $0.length > 0 }
            .map { source.substring(with: $0) }
            .joined(separator: "\n")

        return text.isEmpty ? nil : text
    }

    public func finalSelectionForVariableReplacements(lengthsInSourceOrder replacementLengths: [Int]) -> NSRange? {
        guard replacementLengths.count == sourceRanges.count else {
            return nil
        }

        var accumulatedDelta = 0
        var finalSelection = NSRange(location: 0, length: 0)
        for (range, replacementLength) in zip(sourceRanges, replacementLengths) {
            finalSelection = NSRange(
                location: range.location + accumulatedDelta + replacementLength,
                length: 0
            )
            accumulatedDelta += replacementLength - range.length
        }

        return finalSelection
    }
}

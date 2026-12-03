import Foundation
import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    func activeMathRanges(
        in orderedBlocks: [MarkdownBlock],
        visibilityPolicy: MarkupVisibilityPolicy
    ) -> [NSRange] {
        guard !visibilityPolicy.activeRanges.isEmpty else { return [] }
        let probeLowerBound = visibilityPolicy.activeRanges.map(\.location).min() ?? 0
        let probeUpperBound = visibilityPolicy.activeRanges.map(NSMaxRange).max() ?? 0

        var ranges: [NSRange] = []
        for block in orderedBlocks where block.kind == .mathBlock {
            if block.sourceRange.location > probeUpperBound { break }
            if NSMaxRange(block.sourceRange) < probeLowerBound { continue }
            guard visibilityPolicy.isDisplayMathEditing(block.sourceRange) else { continue }
            ranges.append(block.sourceRange)
        }
        return ranges
    }
}

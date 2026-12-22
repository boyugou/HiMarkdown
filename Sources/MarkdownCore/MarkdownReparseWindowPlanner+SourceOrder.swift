import Foundation

extension MarkdownReparseWindowPlanner {
    public static func sourceOrderedBlocks(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        guard blocks.count > 1 else {
            return blocks
        }

        for index in blocks.indices.dropFirst() {
            if !blocks[index - 1].sourceRange.isOrdered(beforeOrAt: blocks[index].sourceRange) {
                return blocks.sorted { lhs, rhs in
                    lhs.sourceRange.isOrdered(before: rhs.sourceRange)
                }
            }
        }

        return blocks
    }

    public static func sourceOrderedSpans(_ spans: [MarkdownSpan]) -> [MarkdownSpan] {
        guard spans.count > 1 else {
            return spans
        }

        for index in spans.indices.dropFirst() {
            if !spans[index - 1].sourceRange.isOrdered(beforeOrAt: spans[index].sourceRange) {
                return spans.sorted { lhs, rhs in
                    lhs.sourceRange.isOrdered(before: rhs.sourceRange)
                }
            }
        }

        return spans
    }

    public static func blocksAreSourceOrdered(_ blocks: [MarkdownBlock]) -> Bool {
        guard blocks.count > 1 else {
            return true
        }

        for index in blocks.indices.dropFirst() {
            if !blocks[index - 1].sourceRange.isOrdered(beforeOrAt: blocks[index].sourceRange) {
                return false
            }
        }

        return true
    }
}

private extension NSRange {
    func isOrdered(beforeOrAt other: NSRange) -> Bool {
        if location == other.location {
            length >= other.length
        } else {
            location < other.location
        }
    }

    func isOrdered(before other: NSRange) -> Bool {
        if location == other.location {
            length > other.length
        } else {
            location < other.location
        }
    }
}

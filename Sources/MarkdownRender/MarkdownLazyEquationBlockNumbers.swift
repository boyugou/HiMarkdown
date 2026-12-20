import MarkdownCore
import PlatformKit

public struct MarkdownLazyEquationBlockNumbers {
    private let blocks: [MarkdownBlock]
    private var numbersByLocation: [Int: Int]?

    public init(blocks: [MarkdownBlock]) {
        self.blocks = blocks
    }

    mutating func number(for block: MarkdownBlock) -> Int {
        if numbersByLocation == nil {
            numbersByLocation = MarkdownEquationLabels.numbersByBlockLocation(in: blocks)
        }
        return numbersByLocation?[block.sourceRange.location] ?? 1
    }
}

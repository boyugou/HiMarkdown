import Foundation
import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    func sanitizedActiveRanges(_ ranges: [NSRange], sourceLength: Int) -> [NSRange] {
        ranges.filter {
            MarkdownSelectionRangeValidator.isValid($0, sourceLength: sourceLength)
        }
    }
}

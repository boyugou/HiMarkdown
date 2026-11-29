import Foundation
import MarkdownCore

public enum MarkdownHeadingLevelDetector {
    /// Returns the current heading level (1-6) at the selection's line,
    /// or 0 if it's a paragraph (or any non-heading block).
    public static func currentLevel(text: String, selectedRange: NSRange) -> Int {
        let parsed = MarkdownParser().parse(text)
        let location = selectedRange.location
        for block in parsed.blocks {
            if NSLocationInRange(location, block.sourceRange) {
                if case .heading(let level) = block.kind { return level }
                return 0
            }
        }
        return 0
    }
}

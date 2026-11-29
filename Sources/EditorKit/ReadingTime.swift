import Foundation

/// Estimated time to read a body of content at a fixed reading pace.
///
/// `minutes` rounds up to the nearest whole minute and is at least 1 when
/// `wordCount` is positive, and 0 when the content is empty. `displayText`
/// renders the familiar "N min read" affordance, using "1 min read" for any
/// non-empty content of a minute or less, and "" when there is nothing to read.
public struct ReadingTime: Equatable, Sendable {
    public let wordCount: Int
    public let wordsPerMinute: Int

    public init(wordCount: Int, wordsPerMinute: Int = 200) {
        self.wordCount = max(0, wordCount)
        self.wordsPerMinute = max(1, wordsPerMinute)
    }

    public var minutes: Int {
        guard wordCount > 0 else { return 0 }
        let whole = wordCount / wordsPerMinute
        let remainder = wordCount % wordsPerMinute
        let rounded = remainder == 0 ? whole : whole + 1
        return max(1, rounded)
    }

    public var displayText: String {
        guard minutes > 0 else { return "" }
        return "\(minutes) min read"
    }
}

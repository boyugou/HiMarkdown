import Foundation

/// Word and character counts for the editor's current selection, shown in the
/// status bar while a non-empty selection exists. Counts span every selected
/// range (multiple ranges concatenate) using the same CJK-aware word counter as
/// the document statistics.
struct SelectionStatistics: Equatable {
    let words: Int
    let characters: Int

    static let empty = SelectionStatistics(words: 0, characters: 0)

    var isEmpty: Bool { characters == 0 }

    init(words: Int, characters: Int) {
        self.words = words
        self.characters = characters
    }

    /// Counts `selectedText` directly.
    init(selectedText: String) {
        self.characters = selectedText.count
        self.words = WordCount.count(in: selectedText)
    }

    /// Builds selection statistics from the selected ranges over `fullText`.
    /// Out-of-bounds or empty ranges are ignored. Characters sum the surviving
    /// ranges' lengths; words count the newline-joined pieces (the separator
    /// keeps discontiguous selections from merging into one word but is not
    /// itself counted as a character).
    static func from(fullText: NSString, ranges: [NSRange]) -> SelectionStatistics {
        let length = fullText.length
        let pieces = ranges.compactMap { range -> String? in
            guard range.length > 0,
                  range.location >= 0,
                  range.location + range.length <= length else { return nil }
            return fullText.substring(with: range)
        }
        guard !pieces.isEmpty else { return .empty }
        let characters = pieces.reduce(0) { $0 + $1.count }
        let words = WordCount.count(in: pieces.joined(separator: "\n"))
        return SelectionStatistics(words: words, characters: characters)
    }
}

import Foundation

/// Reader-facing statistics for a Markdown document, derived from the already
/// extracted plain content so the status path never re-parses Markdown.
///
/// `words` and `characters` are passed in (content-only, no markup; `characters`
/// includes spaces, matching the status line). `charactersExcludingSpaces` drops
/// whitespace for the statistics popover's spaces-excluded row, and
/// `charactersIncludingSpaces` is the full length of `plainContent`.
/// `sentences` counts runs of terminators — ASCII `.`/`!`/`?` and their
/// full-width CJK forms `。`/`！`/`？` — collapsing consecutive terminators such
/// as `?!` into a single sentence. `paragraphs` counts groups of non-empty
/// lines separated by blank lines.
public struct DocumentStatistics: Equatable, Sendable {
    public let words: Int
    public let characters: Int
    public let charactersExcludingSpaces: Int
    public let charactersIncludingSpaces: Int
    public let sentences: Int
    public let paragraphs: Int
    public let lines: Int
    public let readingTime: ReadingTime

    /// `lines` is the raw source line count (newlines + 1 for non-empty text,
    /// 0 for empty); pass it from the document source since `plainContent` has
    /// markup stripped. Defaults to 0 for callers that don't track it.
    public init(plainContent: String, words: Int, characters: Int, lines: Int = 0) {
        self.words = words
        self.characters = characters
        self.charactersExcludingSpaces = plainContent.reduce(0) { $1.isWhitespace ? $0 : $0 + 1 }
        self.charactersIncludingSpaces = plainContent.count
        self.sentences = Self.countSentences(in: plainContent)
        self.paragraphs = Self.countParagraphs(in: plainContent)
        self.lines = lines
        // `words` counts each CJK glyph as one word, but CJK is read about twice
        // as fast per glyph as an English word, so each CJK glyph contributes
        // half a word-equivalent to the reading-time estimate.
        let cjkCharacters = WordCount.cjkCharacterCount(in: plainContent)
        self.readingTime = ReadingTime(wordCount: words - cjkCharacters / 2)
    }

    /// Raw line count of `source`: newlines + 1 for non-empty text, 0 for empty.
    public static func lineCount(of source: String) -> Int {
        guard !source.isEmpty else { return 0 }
        return source.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
    }

    /// Full statistics for a Markdown source: a whole-document parse plus
    /// plain-content extraction plus several linear text passes — seconds of
    /// work on multi-megabyte documents. Pure value work with no actor
    /// affinity, so callers on the keystroke path run it debounced off the
    /// main actor (see `EditorWorkspaceView`); `MarkdownDocument.statistics`
    /// wraps it in the last-value cache for synchronous one-shot readers.
    public static func compute(for text: String) -> DocumentStatistics {
        let plainContent = MarkdownTextExtractor.plainContent(of: text)
        return DocumentStatistics(
            plainContent: plainContent,
            words: WordCount.count(in: plainContent),
            characters: plainContent.count,
            lines: lineCount(of: text)
        )
    }

    private static let sentenceTerminators: Set<Character> = [".", "!", "?", "。", "！", "？"]

    private static func countSentences(in content: String) -> Int {
        var count = 0
        var inTerminatorRun = false
        for character in content {
            if sentenceTerminators.contains(character) {
                if !inTerminatorRun {
                    count += 1
                    inTerminatorRun = true
                }
            } else {
                inTerminatorRun = false
            }
        }
        return count
    }

    private static func countParagraphs(in content: String) -> Int {
        var count = 0
        var inParagraph = false
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.allSatisfy({ $0.isWhitespace }) {
                inParagraph = false
            } else if !inParagraph {
                count += 1
                inParagraph = true
            }
        }
        return count
    }
}

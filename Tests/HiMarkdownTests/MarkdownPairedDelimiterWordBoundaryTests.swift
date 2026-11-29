import Foundation
import Testing
@testable import HiMarkdown
@testable import MarkdownRender

/// `_` and `'` are also ordinary word characters (snake_case, don't, Bob's), so
/// typing one next to a letter must not open an auto-paired delimiter. Typing
/// `don't` with auto-pairing on used to leave a stray closing quote.
@Suite("Paired delimiter typing at word boundaries")
struct MarkdownPairedDelimiterWordBoundaryTests {
    private func typed(_ delimiter: String, into text: String, caret: Int) -> MarkdownInlineEdit? {
        MarkdownInlineEditor.pairedDelimiterTypingEdit(
            text: text, selectedRange: NSRange(location: caret, length: 0), delimiter: delimiter
        )
    }

    @Test("An apostrophe after a letter at the end of the text is a contraction")
    func apostropheAfterLetterAtEndDoesNotPair() {
        #expect(typed("'", into: "don", caret: 3) == nil)
    }

    @Test("An apostrophe after a letter before a space is a possessive")
    func apostropheAfterLetterBeforeSpaceDoesNotPair() {
        #expect(typed("'", into: "Bob house", caret: 3) == nil)
    }

    @Test("An apostrophe before an existing word does not pair")
    func apostropheBeforeWordDoesNotPair() {
        #expect(typed("'", into: "hello", caret: 0) == nil)
    }

    @Test("An underscore after a letter or digit stays plain")
    func underscoreAfterWordCharacterDoesNotPair() {
        #expect(typed("_", into: "snake", caret: 5) == nil)
        #expect(typed("_", into: "v2", caret: 2) == nil)
    }

    @Test("An underscore after a Han character stays plain")
    func underscoreAfterHanCharacterDoesNotPair() {
        #expect(typed("_", into: "变量", caret: 2) == nil)
    }

    @Test("An apostrophe after an accented letter stays plain")
    func apostropheAfterAccentedLetterDoesNotPair() {
        #expect(typed("'", into: "l", caret: 1) == nil)
        #expect(typed("'", into: "caf\u{E9}", caret: 4) == nil)
    }

    @Test("A quote or underscore typed after a space still pairs")
    func delimiterAfterSpaceStillPairs() throws {
        let quote = try #require(typed("'", into: "say ", caret: 4))
        #expect(quote.replacementString == "''")
        let underscore = try #require(typed("_", into: "an ", caret: 3))
        #expect(underscore.replacementString == "__")
    }

    @Test("A quote typed after an opening bracket or at the start still pairs")
    func delimiterAfterPunctuationOrAtStartStillPairs() throws {
        let afterBracket = try #require(typed("'", into: "(", caret: 1))
        #expect(afterBracket.replacementString == "''")
        let atStart = try #require(typed("'", into: "", caret: 0))
        #expect(atStart.replacementString == "''")
    }
}

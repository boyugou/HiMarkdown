import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SmartPunctuationTests: XCTestCase {
    func testNativeCaretLookupMatchesFullPrefixForUnicodeAndLineEndings() {
        let source = "Start 👩🏽‍💻-字 e\u{301}\r\n-\n(--– ‘ “)" as NSString
        var caret = 0
        while caret <= source.length {
            for typed in ["\"", "'", "-", "a"] {
                XCTAssertEqual(
                    SmartPunctuation.substitution(forTyped: typed, in: source, at: caret),
                    SmartPunctuation.substitution(
                        forTyped: typed,
                        precedingText: source.substring(to: caret)
                    )
                )
            }
            if caret == source.length { break }
            caret = NSMaxRange(source.rangeOfComposedCharacterSequence(at: caret))
        }
        for invalid in [-1, source.length + 1, NSNotFound] {
            XCTAssertNil(SmartPunctuation.substitution(forTyped: "'", in: source, at: invalid))
        }
    }

    func testOpeningDoubleQuoteAtStartAndAfterSpace() {
        XCTAssertEqual(SmartPunctuation.substitution(forTyped: "\"", precedingText: "")?.replacement, "\u{201C}")
        XCTAssertEqual(
            SmartPunctuation.substitution(forTyped: "\"", precedingText: "He said ")?.replacement,
            "\u{201C}"
        )
    }

    func testClosingDoubleQuoteAfterWord() {
        XCTAssertEqual(SmartPunctuation.substitution(forTyped: "\"", precedingText: "the end")?.replacement, "\u{201D}")
    }

    func testApostropheAfterWordIsClosingSingle() {
        XCTAssertEqual(SmartPunctuation.substitution(forTyped: "'", precedingText: "it")?.replacement, "\u{2019}")
    }

    func testOpeningSingleAfterBracket() {
        XCTAssertEqual(SmartPunctuation.substitution(forTyped: "'", precedingText: "(")?.replacement, "\u{2018}")
    }

    func testDoubleHyphenBecomesEnDash() {
        let sub = SmartPunctuation.substitution(forTyped: "-", precedingText: "a-")
        XCTAssertEqual(sub?.replacement, "\u{2013}")
        XCTAssertEqual(sub?.replaceLengthBeforeCaret, 1)
    }

    func testThirdHyphenNotConverted() {
        // Three literal hyphens (`---`, a thematic break) must not be touched —
        // only the en dash → em dash upgrade below converts a third hyphen.
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "--"))
    }

    func testHyphenAfterEnDashBecomesEmDash() {
        // `--` already became an en dash; typing a third `-` upgrades it to an
        // em dash, replacing the single en-dash character before the caret.
        let sub = SmartPunctuation.substitution(forTyped: "-", precedingText: "a\u{2013}")
        XCTAssertEqual(sub?.replacement, "\u{2014}")
        XCTAssertEqual(sub?.replaceLengthBeforeCaret, 1)
    }

    func testHyphenAfterEmDashIsNotConverted() {
        // A fourth hyphen after an em dash leaves the em dash alone.
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "a\u{2014}"))
    }

    func testHyphenAtLineStartNotConverted() {
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "\n-"))
    }

    func testHyphenAtCRLFLineStartNotConverted() {
        // A CRLF line ending is a single grapheme: the line-start suppression
        // must still fire so `--` at the top of a CRLF line stays literal.
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "a\r\n-"))
    }

    func testOrdinaryCharacterUnchanged() {
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "a", precedingText: "x"))
    }

    // MARK: Em-dash preference

    func testDoubleHyphenBecomesEmDashWhenPreferred() {
        // With the preference on, `--` skips the en-dash step and converts the
        // second hyphen straight to an em dash.
        let sub = SmartPunctuation.substitution(forTyped: "-", precedingText: "a-", preferEmDashes: true)
        XCTAssertEqual(sub?.replacement, "\u{2014}")
        XCTAssertEqual(sub?.replaceLengthBeforeCaret, 1)
    }

    func testEmDashPreferenceLeavesThirdHyphenAloneAfterEmDash() {
        // There is no intermediate en dash to upgrade, so a third hyphen typed
        // after the directly-produced em dash stays literal.
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "a\u{2014}", preferEmDashes: true))
    }

    func testEmDashPreferenceDoesNotUpgradeAnExistingEnDash() {
        // A document may already contain an en dash from before the preference
        // was on; with the preference on the third-hyphen upgrade is disabled, so
        // typing `-` after it stays literal rather than silently rewriting it.
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "a\u{2013}", preferEmDashes: true))
    }

    func testEmDashPreferenceStillGuardsLineStart() {
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "\n-", preferEmDashes: true))
    }

    func testEmDashPreferenceDoesNotConvertThirdLiteralHyphen() {
        XCTAssertNil(SmartPunctuation.substitution(forTyped: "-", precedingText: "--", preferEmDashes: true))
    }
}

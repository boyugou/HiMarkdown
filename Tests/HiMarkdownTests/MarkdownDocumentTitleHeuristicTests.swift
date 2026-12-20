import XCTest
@testable import MarkdownExport

final class MarkdownDocumentTitleHeuristicTests: XCTestCase {
    private func suggest(_ text: String) -> String? {
        MarkdownDocumentTitleHeuristic.suggestedTitle(from: text)
    }

    func testReturnsFirstAtxHeading() {
        XCTAssertEqual(suggest("# Project Notes\n\nBody text"), "Project Notes")
    }

    /// `suggestedTitle` memoizes its single most recent (source, result) pair
    /// (multiple UI surfaces read the same document's title per keystroke) —
    /// repeated calls with the same source must keep returning the correct
    /// result, not a stale one from before the memo was populated.
    func testRepeatedCallsWithTheSameSourceReturnTheSameResult() {
        let source = "# Repeated Title\n\nBody"
        XCTAssertEqual(suggest(source), "Repeated Title")
        XCTAssertEqual(suggest(source), "Repeated Title")
        XCTAssertEqual(suggest(source), "Repeated Title")
    }

    /// Alternating between two different sources must not stick on whichever
    /// was memoized first — the single-slot cache has to actually update when
    /// the source changes, not just short-circuit on the FIRST computed value.
    func testAlternatingBetweenTwoSourcesReturnsEachOwnResult() {
        let first = "# First Title\n"
        let second = "# Second Title\n"
        XCTAssertEqual(suggest(first), "First Title")
        XCTAssertEqual(suggest(second), "Second Title")
        XCTAssertEqual(suggest(first), "First Title")
        XCTAssertEqual(suggest(second), "Second Title")
    }

    /// A memoized "no heading found" result (`nil`) must also be returned
    /// correctly on a repeated call, not just a memoized non-nil title.
    func testRepeatedCallsWithNoHeadingStayNil() {
        let source = "Just a paragraph, no heading here.\n"
        XCTAssertNil(suggest(source))
        XCTAssertNil(suggest(source))
    }

    func testStripsInlineMarkdownFromHeading() {
        XCTAssertEqual(
            suggest("# **Bold** and *italic* and `code` notes"),
            "Bold and italic and code notes"
        )
    }

    func testKeepsLinkTextDropsURL() {
        XCTAssertEqual(
            suggest("# Read [the spec](https://example.com)"),
            "Read the spec"
        )
    }

    func testKeepsImageAltDropsImageURL() {
        XCTAssertEqual(suggest("# Logo ![icon](/img/x.png)"), "Logo icon")
    }

    func testFindsFirstHeadingBelowFrontMatter() {
        let source = """
        ---
        title: ignored
        ---
        # Real Title
        Body
        """
        XCTAssertEqual(suggest(source), "Real Title")
    }

    func testFindsHeadingBelowTomlFrontMatter() {
        let source = """
        +++
        title = "ignored"
        +++
        # TOML Title
        """
        XCTAssertEqual(suggest(source), "TOML Title")
    }

    func testHandlesSetextHeading() {
        XCTAssertEqual(
            suggest("Underlined Title\n==========\n\nBody"),
            "Underlined Title"
        )
    }

    func testIgnoresAtxAndSetextTextInAnOpenTildeFence() {
        let source = ["~~~~text", "# Code comment", "~~~", "Example separator", "---", "~~~~ still code", "# Also code"]
            .joined(separator: "\r\n")
        XCTAssertNil(suggest(source))
        XCTAssertEqual(suggest(source + "\r\n~~~~\r\n\r\nActual document\r\n========="), "Actual document")
    }

    func testSkipsLeadingProseToFindFirstHeading() {
        let source = "Intro paragraph\n\n## Section One\n\nMore"
        XCTAssertEqual(suggest(source), "Section One")
    }

    func testReturnsNilWhenNoHeading() {
        XCTAssertNil(suggest("Just some prose with no heading.\n\nMore prose."))
    }

    func testReturnsNilForEmptyHeading() {
        XCTAssertNil(suggest("#\n\n##  \n"))
    }

    func testStripsTrailingClosingHashes() {
        XCTAssertEqual(suggest("# Heading ##"), "Heading")
    }

    func testReplacesPathIllegalCharacters() {
        // The slash, colon, and backslash are unsafe in filenames; they become
        // spaces and the result is whitespace-collapsed.
        XCTAssertEqual(suggest("# A/B: notes \\ draft"), "A B notes draft")
    }

    func testStripsLeadingDotsSoFileIsNotHidden() {
        XCTAssertEqual(suggest("# .config draft"), "config draft")
    }

    func testTruncatesLongHeadingAtWordBoundary() {
        let long = String(repeating: "word ", count: 30) // 5 chars × 30 = 150
        let result = suggest("# \(long)")
        XCTAssertNotNil(result)
        XCTAssertLessThanOrEqual(result!.count, 60)
        XCTAssertFalse(result!.hasSuffix(" "))
        XCTAssertTrue(result!.allSatisfy { $0.isLetter || $0 == " " })
    }

    func testThematicBreakAfterEmptyLineIsNotASetextHeading() {
        XCTAssertNil(suggest("Intro\n\n---\n\nMore"))
    }
}

import XCTest
@testable import HiMarkdown

final class CodeLanguageFilterTests: XCTestCase {
    private let popular = ["swift", "python", "javascript", "typescript"]
    private let all = ["swift", "python", "javascript", "typescript", "java", "kotlin", "ruby", "go", "rust"]

    private func languages(_ query: String) -> [String] {
        CodeLanguageFilter.candidates(query: query, all: all, popular: popular, plainTitle: "Plain")
            .map(\.language)
    }

    func testEmptyQueryListsPlainThenPopularThenRestAlphabetically() {
        let result = languages("")
        XCTAssertEqual(result.first, "", "Plain leads the list")
        // Popular block keeps its given order right after Plain.
        XCTAssertEqual(Array(result.dropFirst().prefix(4)), popular)
        // The remainder is the non-popular languages, alphabetically.
        XCTAssertEqual(Array(result.dropFirst(5)), ["go", "java", "kotlin", "ruby", "rust"])
    }

    func testPrefixQueryRanksPopularPrefixFirst() {
        // "ja" prefixes javascript (popular) and java (non-popular); the popular
        // one ranks ahead even though "java" sorts earlier alphabetically.
        let result = languages("ja")
        XCTAssertEqual(result, ["javascript", "java"])
    }

    func testExactMatchOutranksLongerPrefixMatch() {
        // "go" is an exact match (non-popular); nothing else contains "go".
        XCTAssertEqual(languages("go"), ["go"])
    }

    func testSubstringMatchesIncludedAfterPrefixMatches() {
        // "ru" prefixes ruby and rust; both non-popular, kept in alpha order.
        XCTAssertEqual(languages("ru"), ["ruby", "rust"])
    }

    func testPlainSynonymSurfacesPlainRow() {
        XCTAssertEqual(languages("pl").first, "", "a 'pl' query (prefix of 'plain') shows the Plain row")
        XCTAssertTrue(languages("plain").contains(""), "'plain' surfaces the Plain row")
    }

    func testNonMatchingQueryReturnsNoLanguages() {
        XCTAssertTrue(languages("zzz").isEmpty)
    }

    func testQueryIsCaseAndWhitespaceInsensitive() {
        XCTAssertEqual(languages("  PY "), ["python"])
    }

    private func initialLanguage(_ current: String?, query: String = "") -> String? {
        let candidates = CodeLanguageFilter.candidates(
            query: query, all: CodeLanguageFilter.languages(all, including: current), popular: popular,
            plainTitle: "Plain"
        )
        let index = CodeLanguageFilter.initialSelection(in: candidates, query: query, current: current)
        return candidates.indices.contains(index) ? candidates[index].language : nil
    }

    func testPickerOpensOnTheLanguageOfTheBlock() {
        for language in all {
            XCTAssertEqual(initialLanguage(language), language)
        }
        XCTAssertEqual(initialLanguage(" Rust "), "rust")
        for plain in [nil, "", "text"] {
            XCTAssertEqual(initialLanguage(plain), "")
        }
    }

    func testUnknownLanguageOfTheBlockIsListedAndKept() {
        XCTAssertEqual(initialLanguage("zed"), "zed")
        XCTAssertEqual(CodeLanguageFilter.languages(all, including: "Swift"), all)
        XCTAssertEqual(CodeLanguageFilter.languages(all, including: "text"), all)
    }

    func testFilteringSelectsTheBestMatch() {
        XCTAssertEqual(initialLanguage("rust", query: "py"), "python")
        XCTAssertNil(initialLanguage("rust", query: "zzz"))
    }
}

import XCTest
@testable import HiMarkdown

final class MarkdownVisibleTextSearchTests: XCTestCase {
    private func replaced(
        _ query: String, with text: String, in source: String, includesHiddenSource: Bool = false
    ) -> String {
        let parser = MarkdownParser()
        let document = parser.parse(source)
        let matches = MarkdownVisibleTextSearch.matches(
            of: query, in: document, nestedSpans: parser.nestedLinkSpans(source, blocks: document.blocks),
            includesHiddenSource: includesHiddenSource
        )
        return matches.reversed().reduce(source) {
            ($0 as NSString).replacingCharacters(in: $1, with: text)
        }
    }

    func testReplacementChangesTheDisplayedAliasAndLeavesThePageNameIntact() {
        let source = "Trip [[Trip|Trip plan]] **[[Trip|Sky]]** [[Trip]]"
        XCTAssertEqual(replaced("Trip", with: "Day", in: source), "Day [[Trip|Day plan]] **[[Trip|Sky]]** [[Day]]")
        XCTAssertEqual(
            replaced("Trip", with: "Day", in: source, includesHiddenSource: true),
            "Day [[Day|Day plan]] **[[Day|Sky]]** [[Day]]"
        )
        XCTAssertEqual(MarkdownInlineText.visible(in: source), "Trip Trip plan Sky Trip")
    }

    func testReplacementLeavesAddressesAndImageSourcesAlone() {
        let source = """
        Record lake levels. Use the **lake** list and open the [lake forecast](https://example.org/lake).

        **[lake](https://example.org/lake)** and ![lake](lake.png)

        | Site | Status |
        | --- | --- |
        | lake | confirmed |

        `lake`
        """
        let expected = """
        Record bay levels. Use the **bay** list and open the [bay forecast](https://example.org/lake).

        **[bay](https://example.org/lake)** and ![lake](lake.png)

        | Site | Status |
        | --- | --- |
        | bay | confirmed |

        `bay`
        """
        XCTAssertEqual(replaced("lake", with: "bay", in: source), expected)
        XCTAssertFalse(replaced("lake", with: "bay", in: source, includesHiddenSource: true).contains("lake"))
    }

    func testReplacementLeavesFormulasAndFenceMarkupAlone() {
        let source = "A frac of $\\frac{1}{2}$\n\n$$\n\\frac{a}{b}\n$$\n\n```frac\nfrac()\n```\n"
        XCTAssertEqual(
            replaced("frac", with: "part", in: source),
            "A part of $\\frac{1}{2}$\n\n$$\n\\frac{a}{b}\n$$\n\n```frac\npart()\n```\n"
        )
    }

    func testMatchesAreWholeCharactersAndWords() {
        let document = MarkdownParser().parse("chamber Amber ambergris 👩‍🚀")
        func count(_ query: String, _ rule: MarkdownVisibleTextSearch.WordMatch = .contains) -> Int {
            MarkdownVisibleTextSearch.matches(of: query, in: document, wordMatch: rule).count
        }
        XCTAssertEqual(count("amber"), 3)
        XCTAssertEqual(count("amber", .startsWith), 2)
        XCTAssertEqual(count("amber", .fullWord), 1)
        XCTAssertEqual(count("👩"), 0, "Part of an emoji is not a visible match")
        XCTAssertEqual(count("👩‍🚀"), 1)
        XCTAssertEqual(count(""), 0)
    }

    func testTouchingAHiddenRangeIsFoundAtEveryPosition() {
        let hidden = [NSRange(location: 2, length: 3), NSRange(location: 9, length: 1)]
        let touching = (0..<12).filter { MarkdownVisibleTextSearch.touches(hidden, NSRange(location: $0, length: 1)) }
        XCTAssertEqual(touching, [2, 3, 4, 9])
        XCTAssertFalse(MarkdownVisibleTextSearch.touches([], NSRange(location: 0, length: 4)))
    }
}

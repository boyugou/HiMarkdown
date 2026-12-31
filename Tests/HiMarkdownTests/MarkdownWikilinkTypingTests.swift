import EditorKit
import MarkdownCore
import XCTest

/// Which names are offered while a link by name is written, and what a chosen one writes.
final class MarkdownWikilinkTypingTests: XCTestCase {
    /// `|` in `marked` is the caret.
    private func draft(_ marked: String) -> (source: NSString, caret: Int, draft: MarkdownWikilinkDraft?) {
        let caret = (marked as NSString).range(of: "‸").location
        let source = marked.replacingOccurrences(of: "‸", with: "") as NSString
        return (source, caret, MarkdownWikilinkDraft(in: source, caret: caret))
    }

    private func choosing(_ name: String, in marked: String) throws -> String {
        let (source, _, draft) = draft(marked)
        let edit = try XCTUnwrap(draft, marked).edit(choosing: name)
        let result = NSMutableString(string: source.replacingCharacters(
            in: edit.replacementRange, with: edit.replacementString
        ))
        XCTAssertEqual(edit.selectedRangeAfterEdit.length, 0)
        result.insert("‸", at: edit.selectedRangeAfterEdit.location)
        return result as String
    }

    private func parts(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }

    private func names(
        _ query: String, from directory: String = "", recent: [String] = [], excluding: String? = nil,
        limit: Int = 50, in files: [String]
    ) -> [String] {
        MarkdownWikilinkSearch(files.map(parts)).suggestions(
            for: query, from: parts(directory), excluding: excluding.map(parts), recent: recent.map(parts), limit: limit
        ).map(\.text)
    }

    func testTheNameThatIsBeingWritten() {
        let cases: [(String, page: String?, query: String)] = [
            ("See [[‸", nil, ""), ("[[Bud‸", nil, "Bud"), ("[[ 预算‸", nil, "预算"), ("[[travel/Bud‸", nil, "travel/Bud"),
            ("[[Bud‸]]", nil, "Bud"), ("[[Bud‸get|label]]", nil, "Bud"), ("![[Bud‸", nil, "Bud"),
            ("[[Budget#‸", "Budget", ""), ("[[Budget#Fo‸od]]", "Budget", "Fo"), ("[[#Fo‸", "", "Fo"),
            ("[[Budget#Food#Lu‸", "Budget", "Lu"), ("[[[Bud‸", nil, "Bud"), (#"\\[[Bud‸"#, nil, "Bud")
        ]
        for (text, page, query) in cases {
            let draft = draft(text).draft
            XCTAssertNotNil(draft, text)
            XCTAssertEqual(draft?.page, page, text)
            XCTAssertEqual(draft?.query, query, text)
        }
        for text in [
            "[‸", "[Bud‸", "`[[Bud‸`", "`[[Bud‸", "see <a title=\"[[Bud‸", "Bud‸", "[[Budget|la‸", "[[Budget]]‸",
            "[[Budget]‸",
            "[[Budget\nBud‸", #"\[[Bud‸"#, "[a][b‸", "[[" + String(repeating: "x", count: 1_200) + "‸"
        ] {
            XCTAssertNil(draft(text).draft, text)
        }
    }

    func testAChosenNameClosesTheLinkAndKeepsItsLabel() throws {
        XCTAssertEqual(try choosing("Budget", in: "See [[bud‸ and more"), "See [[Budget]]‸ and more")
        XCTAssertEqual(try choosing("Budget", in: "[[bud‸]] and more"), "[[Budget]]‸ and more")
        XCTAssertEqual(try choosing("Budget", in: "[[bu‸ild|the plan]]."), "[[Budget|the plan]]‸.")
        XCTAssertEqual(try choosing("Budget", in: "[[bu‸ild#Food]]"), "[[Budget#Food]]‸")
        XCTAssertEqual(try choosing("Budget", in: #"| [[bu‸ild\|the plan]] |"#), #"| [[Budget\|the plan]]‸ |"#)
        XCTAssertEqual(try choosing("Budget", in: "[[bud‸ and [[Other]]"), "[[Budget]]‸ and [[Other]]")
        XCTAssertEqual(try choosing("Budget", in: "[[bud‸\nmore]]"), "[[Budget]]‸\nmore]]")
        XCTAssertEqual(try choosing("Food", in: "[[Budget#f‸"), "[[Budget#Food]]‸")
        XCTAssertEqual(try choosing("Food", in: "[[Budget#f‸un|label]]"), "[[Budget#Food|label]]‸")
        XCTAssertEqual(try choosing("预算 😀", in: "[[预‸]]。"), "[[预算 😀]]‸。")

        let (source, caret, draft) = draft("[[c#‸]]")
        let page = try XCTUnwrap(draft).asPage(in: source, caret: caret)
        XCTAssertNil(page.page)
        XCTAssertEqual(page.query, "c#")
        XCTAssertEqual(page.edit(choosing: "C#").replacementRange, NSRange(location: 2, length: 2))
    }

    func testTheOrderOfTheNames() {
        let files = ["Budget.md", "Old budget.md", "Subbudget.md", "Budget 2027.md", "Zebra.md", "work/Budget plan.md"]
        XCTAssertEqual(
            names("budget", in: files), ["Budget", "Budget 2027", "Budget plan", "Old budget", "Subbudget"]
        )
        XCTAssertEqual(names("budget", from: "work", in: files).prefix(2), ["Budget", "Budget plan"])
        XCTAssertEqual(names("budget", recent: ["work/Budget plan.md"], in: files).prefix(2), ["Budget", "Budget plan"])
        XCTAssertEqual(names("budget", excluding: "Budget.md", in: files).first, "Budget 2027")
        XCTAssertEqual(names("nothing", in: files), [])

        XCTAssertEqual(
            names("", from: "work", recent: ["Zebra.md", "gone.md", "Budget 2027.md"], limit: 4, in: files),
            ["Zebra", "Budget 2027", "Budget plan", "Budget"]
        )
        XCTAssertEqual(names("", in: ["Day 10.md", "Day 2.md", "Day 1.md"]), ["Day 1", "Day 2", "Day 10"])
    }

    func testAccentsCapitalLettersAndOtherScripts() {
        let files = ["Re\u{301}sume\u{301}.md", "旅行预算.md", "Übersicht.md", "ｆｕｌｌ.md"]
        XCTAssertEqual(names("RESUME", in: files), ["Re\u{301}sume\u{301}"])
        XCTAssertEqual(names("résu", in: files).count, 1)
        XCTAssertEqual(names("预算", in: files), ["旅行预算"])
        XCTAssertEqual(names("uber", in: files), ["Übersicht"])
        XCTAssertEqual(names("full", in: files), ["ｆｕｌｌ"])
    }

    func testMatchingRespectsEachNameAndTheBestOccurrenceWithinIt() {
        let files = ["aaa-a.md", "za-a-a.md", "end.md", "start.md", "Trips/Map.md"]
        XCTAssertEqual(names("a-a", in: files), ["za-a-a", "aaa-a"])
        XCTAssertEqual(names("dst", in: files), [])
        XCTAssertEqual(names("trips", in: files), [])
        XCTAssertEqual(names("trips/ma", in: files), ["Map"])
        XCTAssertEqual(names("", limit: 0, in: files), [])
        XCTAssertEqual(names("a", limit: -1, in: files), [])
    }

    func testTheShortestTextThatMeansThePage() throws {
        let files = [
            "Plan.md", "work/Plan.md", "work/old/Plan.md", "home/Plan.md", "home/Plan.txt", "C#.md", "Issue #5.md",
            "a]b.md", "Version 2.1.md", "x/work/Plan.md", "x|y/Plan.md"
        ]
        let pages = MarkdownWikilinkPages(files.map(parts))
        for directory in ["", "work", "work/old", "home", "x", "new"] {
            for file in files {
                let text = pages.text(linkingTo: parts(file), from: parts(directory))
                guard let text else {
                    XCTAssertTrue(["a]b.md", "x|y/Plan.md"].contains(file), "\(file) from \(directory)")
                    continue
                }
                let link = try XCTUnwrap(MarkdownWikilink(target: text), text)
                let found = link.readings.lazy.compactMap { pages.page(for: $0, from: self.parts(directory)) }.first
                XCTAssertEqual(found, parts(file), "\(text) from \(directory)")
            }
        }
        func text(_ file: String, from directory: String) -> String? {
            pages.text(linkingTo: parts(file), from: parts(directory))
        }
        XCTAssertEqual(text("work/Plan.md", from: "work"), "Plan")
        XCTAssertEqual(text("Plan.md", from: ""), "Plan")
        XCTAssertEqual(text("Plan.md", from: "work"), "../Plan")
        XCTAssertEqual(text("home/Plan.md", from: ""), "home/Plan")
        XCTAssertEqual(text("home/Plan.txt", from: "home"), "Plan.txt")
        XCTAssertEqual(text("Version 2.1.md", from: "home"), "Version 2.1")
        XCTAssertEqual(text("C#.md", from: "home"), "C#")
    }

    func testHeadingsOfADocument() {
        let document = MarkdownParser().parse(
            "# Budget\n\n## **Food** & [Drink](a.md)\n\n## Food\n\n## Food\n\n### Lists [a|b]\n\n```\n# no\n```\n"
        )
        func headings(_ query: String) -> [MarkdownWikilinkSuggestion] {
            MarkdownWikilinkSearch.headings(in: document, matching: query)
        }
        XCTAssertEqual(headings("").map(\.title), ["Budget", "Food & Drink", "Food", "Lists [a|b]"])
        XCTAssertEqual(headings("").map(\.headingLevel), [1, 2, 2, 3])
        XCTAssertEqual(headings("drink").map(\.text), ["Food & Drink"])
        XCTAssertEqual(headings("nothing"), [])
        for heading in headings("") {
            let link = MarkdownWikilink(target: "Page#" + heading.text)
            let found = MarkdownHeadingAnchor.heading(
                forDestination: link?.heading ?? "", in: document, source: document.source
            )
            XCTAssertNotNil(found, heading.text)
        }
    }

    func testAKeyPressInALargeFolderIsFast() {
        let files = (0..<20_000).map { ["Folder \($0 % 300)", "Notes about subject \($0) and résumé.md"] }
        let search = MarkdownWikilinkSearch(files)
        var samples = TypingSweep.Samples()
        for query in ["", "n", "19", "subject 1", "resume", "nothing here"] {
            var results: [MarkdownWikilinkSuggestion] = []
            samples.record(query) { results = search.suggestions(for: query, from: ["Folder 7"]) }
            XCTAssertEqual(results.count, query == "nothing here" ? 0 : 50, query)
        }
        // Count every search, including the first, excluding time the runner scheduled another process.
        XCTAssertLessThan(samples.cpu.max() ?? .infinity, 500, samples.summary(label: "wikilink search"))
    }

    func testBracketsOfAnotherKeyboard() {
        func result(_ marked: String) -> String? {
            let caret = (marked as NSString).range(of: "‸").location
            let source = marked.replacingOccurrences(of: "‸", with: "") as NSString
            return MarkdownWikilinkBrackets.edit(in: source, caret: caret).map { edit in
                let text = source.replacingCharacters(
                    in: edit.replacementRange,
                    with: edit.replacementString
                ) as NSString
                return text.replacingCharacters(in: edit.selectedRangeAfterEdit, with: "‸")
            }
        }
        XCTAssertEqual(result("见【【‸"), "见[[‸]]")
        XCTAssertEqual(result("见【【‸】】。"), "见[[‸]]。")
        XCTAssertEqual(result("见【【‸】。"), "见[[‸]]。")
        XCTAssertEqual(result("［［‸ x"), "[[‸]] x")
        XCTAssertEqual(result("【【‸预算"), "[[‸预算", "the name is there already")
        XCTAssertEqual(result("[[预算】】‸"), "[[预算]]‸")
        XCTAssertEqual(result("[[预算】】‸]]。"), "[[预算]]‸。")
        XCTAssertNil(result("`【【‸`"))
        XCTAssertNil(result("【‸"))
        XCTAssertNil(result("【注】】‸"))
        XCTAssertNil(result("【‸【"))
    }
}

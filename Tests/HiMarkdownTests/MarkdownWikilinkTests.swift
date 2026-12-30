import EditorKit
import MarkdownCore
import XCTest

/// What a link by name means, and which page of a folder it finds.
final class MarkdownWikilinkTests: XCTestCase {
    private func link(_ target: String) throws -> MarkdownWikilink {
        try XCTUnwrap(MarkdownWikilink(target: target), target)
    }

    private func page(_ target: String, from directory: String = "", in files: [String]) throws -> String? {
        MarkdownWikilinkPages(files.map(parts)).page(for: try link(target), from: parts(directory))?
            .joined(separator: "/")
    }

    private func newPage(
        _ target: String, from directory: String = "", in files: [String] = [], folders: [String] = []
    ) throws -> String? {
        MarkdownWikilinkPages(files.map(parts), folders: folders.map(parts))
            .newPage(for: try link(target), from: parts(directory))?.joined(separator: "/")
    }

    private func parts(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }

    func testNamesOfPagesAndHeadings() throws {
        let cases: [(String, [String], String?)] = [
            ("Budget", ["Budget"], nil),
            ("travel/Budget", ["travel", "Budget"], nil),
            (" travel / Budget ", ["travel", "Budget"], nil),
            ("./Budget", ["Budget"], nil),
            ("../Budget", ["..", "Budget"], nil),
            ("Budget#Food & Drink", ["Budget"], "#food-drink"),
            ("Budget#Food#Lunch", ["Budget"], "#lunch"),
            ("#Food", [], "#food"),
            ("C#", ["C#"], nil),
            ("Version 2.1", ["Version 2.1"], nil),
            ("预算#餐饮", ["预算"], "#餐饮")
        ]
        for (target, path, heading) in cases {
            let link = try link(target)
            XCTAssertEqual(link.path, path, target)
            XCTAssertEqual(link.heading, heading, target)
        }
        for target in ["", "  ", "#", "/etc/passwd", "travel/", "a//b", "..", "a/../b", "https://example.org/a"] {
            let link = MarkdownWikilink(target: target)
            XCTAssertTrue(link == nil || link?.path == ["#"], target)
        }
    }

    func testTheReadingsOfALink() throws {
        func readings(_ target: String) throws -> [String] {
            try link(target).readings.map { $0.path.joined(separator: "/") + ($0.heading ?? "") }
        }
        XCTAssertEqual(try readings("Budget"), ["Budget"])
        XCTAssertEqual(try readings("Budget#Food"), ["Budget#Food", "Budget#food"])
        XCTAssertEqual(try readings("#Food"), ["#food"])
        XCTAssertEqual(try readings("Meeting: Budget"), ["Meeting: Budget", "Meeting Budget"])
        XCTAssertEqual(try readings("10/12"), ["10/12", "10 12"])
        XCTAssertEqual(try page("Meeting: Budget", in: ["work/Meeting Budget.md"]), "work/Meeting Budget.md")
        XCTAssertNil(try link("Budget#Food").readings[0].heading, "all of it is the name of a page")
        XCTAssertEqual(
            try readings("Issue #12#Cause"), ["Issue #12#Cause", "Issue #12#cause", "Issue#cause"],
            "a part of the page Issue #12"
        )
    }

    func testTheLinkAtACharacter() {
        let source = "See **[[Page]]** and [[travel/Budget#Food|the plan]].\n\n| A |\n| --- |\n| [[Page\\|label]] |\n"
        let document = MarkdownParser().parse(source)
        func link(at text: String) -> MarkdownWikilink? {
            MarkdownWikilink(in: document, at: (source as NSString).range(of: text).location)
        }
        XCTAssertEqual(link(at: "Page]]")?.path, ["Page"])
        XCTAssertEqual(link(at: "the plan")?.path, ["travel", "Budget"])
        XCTAssertEqual(link(at: "the plan")?.heading, "#food")
        XCTAssertEqual(link(at: "label")?.path, ["Page"], "the backslash belongs to the table")
        XCTAssertNil(link(at: "See"))
    }

    func testThePageBesideTheDocumentThenFromTheTopThenAnywhere() throws {
        let files = ["Budget.md", "travel/Budget.md", "travel/spain/Food.md", "work/Plan.md", "work/old/Plan.md"]
        XCTAssertEqual(try page("Budget", in: files), "Budget.md")
        XCTAssertEqual(try page("Budget", from: "travel", in: files), "travel/Budget.md")
        XCTAssertEqual(try page("Budget", from: "work", in: files), "Budget.md")
        XCTAssertEqual(try page("Food", from: "work", in: files), "travel/spain/Food.md")
        XCTAssertEqual(try page("spain/Food", from: "work", in: files), "travel/spain/Food.md")
        XCTAssertEqual(try page("work/Plan", from: "travel/spain", in: files), "work/Plan.md")
        XCTAssertEqual(try page("Plan", from: "travel", in: files), "work/Plan.md", "the nearest one")
        XCTAssertEqual(try page("Plan", from: "work/old", in: files), "work/old/Plan.md")
        XCTAssertNil(try page("france/Food", in: files))
        XCTAssertNil(try page("Foo", in: files))
    }

    func testAPathWithDotsIsOnlyAPath() throws {
        let files = ["a/Page.md", "b/Page.md", "Top.md"]
        XCTAssertEqual(try page("../b/Page", from: "a", in: files), "b/Page.md")
        XCTAssertEqual(try page("../Top", from: "a", in: files), "Top.md")
        XCTAssertNil(try page("../Page", from: "a", in: files))
        XCTAssertNil(try page("../Top", in: files), "above the folder")
    }

    func testCapitalsAccentsAndExtensions() throws {
        let files = ["Café.markdown", "notes.txt", "notes.md", "Version 2.1.md", "Node.js.md", "Plan.md", "x/plan.md"]
        XCTAssertEqual(try page("cafe\u{301}", in: files), "Café.markdown")
        XCTAssertEqual(try page("Notes", in: files), "notes.md")
        XCTAssertEqual(try page("notes.txt", in: files), "notes.txt")
        XCTAssertEqual(try page("version 2.1", in: files), "Version 2.1.md")
        XCTAssertEqual(try page("Node.js", in: files), "Node.js.md")
        XCTAssertNil(try page("Version 2", in: files))
        XCTAssertEqual(try page("plan", from: "y", in: ["a/Plan.md", "b/plan.md"]), "b/plan.md")
        XCTAssertEqual(try page("Plan", from: "y", in: ["a/plan.md", "b/Plan.md"]), "b/Plan.md")
    }

    func testThePlaceOfANewPage() throws {
        XCTAssertEqual(try newPage("Budget", from: "travel"), "travel/Budget.md")
        XCTAssertEqual(try newPage("Version 2.1"), "Version 2.1.md")
        XCTAssertEqual(try newPage("list.txt"), "list.txt")
        XCTAssertEqual(try newPage("../Budget", from: "travel"), "Budget.md")
        XCTAssertNil(try newPage("../Budget"))
        XCTAssertNil(try newPage("map.png"), "a picture is not written")
        let files = ["work/Plan.md", "travel/work/Plan.md"]
        XCTAssertEqual(try newPage("work/New", from: "home", in: files), "work/New.md")
        XCTAssertEqual(try newPage("work/New", from: "travel", in: files), "travel/work/New.md")
        XCTAssertEqual(try newPage("play/New", from: "travel", in: files), "travel/play/New.md")
        XCTAssertEqual(try newPage("empty/New", from: "travel", in: files, folders: ["Empty"]), "Empty/New.md")
        XCTAssertEqual(try newPage("WORK/a/New", from: "Travel", in: files), "travel/work/a/New.md")
        let pages = MarkdownWikilinkPages(files.map(parts))
        XCTAssertEqual(
            pages.newPage(for: try link("empty/New"), from: ["travel"], hasFolder: { $0 == ["empty"] }),
            ["empty", "New.md"]
        )
    }

    /// Such a file would be hidden, or have a slash in the Finder.
    func testTheFileNameOfANewPage() throws {
        XCTAssertEqual(try newPage(".NET"), "NET.md")
        XCTAssertEqual(try newPage("Meeting: Budget"), "Meeting Budget.md")
        XCTAssertEqual(try newPage(".config/a\\b"), "config/a b.md")
        XCTAssertNil(try newPage("..."))
        XCTAssertEqual(try newPage("Issue #12"), "Issue.md")
    }

    func testFilesBesideADocument() throws {
        let document = URL(fileURLWithPath: "/notes/a/Index.md")
        XCTAssertEqual(try link("Page").documents(beside: document).first?.path, "/notes/a/Page.md")
        XCTAssertEqual(try link("Page.txt").documents(beside: document).map(\.path), ["/notes/a/Page.txt"])
        XCTAssertEqual(try link("../b/map.png").file(beside: document)?.path, "/notes/b/map.png")
    }

    func testALargeFolderIsFastEnoughForAClick() throws {
        let files = (0..<20_000).map { ["folder \($0 % 200)", "Página número \($0).md"] }
        let link = try link("página número 19999")
        var samples = TypingSweep.Samples()
        var page: [String]?
        samples.record("resolve link") { page = MarkdownWikilinkPages(files).page(for: link, from: ["folder 3"]) }
        XCTAssertEqual(page, files.last)
        XCTAssertLessThan(samples.cpu.first ?? .infinity, 1000, samples.summary(label: "wikilink click"))
    }
}

import EditorKit
import MarkdownCore
import XCTest

/// Links by name after a page or a folder has another name or place.
final class MarkdownWikilinkMovesTests: XCTestCase {
    private func parts(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }

    /// What is in the document `path` after `old` has become `new`. `files` are the ones after that.
    private func text(
        _ text: String, in path: String, moving old: String?, to new: String, files: [String]
    ) -> String? {
        MarkdownWikilinkMoves(
            [.init(from: old.map(parts), to: parts(new))], documents: (files + [path]).map(parts)
        ).text(text, ofDocumentAt: parts(path))
    }

    func testANewNameKeepsLabelsHeadingsAndTheWayItWasWritten() {
        let old = """
        See [[Budget]], [[ budget |the money]] and **[[work/Budget#Food|food]]** or [[Budget.md]].

        | A | B |
        |---|---|
        | [[Budget\\|x]] | [[Other]] |
        """
        XCTAssertEqual(text(old, in: "Index.md", moving: "work/Budget.md", to: "work/Money.md", files: [
            "work/Money.md", "Other.md"
        ]), """
        See [[Money]], [[ Money |the money]] and **[[work/Money#Food|food]]** or [[Money.md]].

        | A | B |
        |---|---|
        | [[Money\\|x]] | [[Other]] |
        """)
    }

    func testANewPlaceChangesOnlyLinksThatNameTheOldOne() {
        XCTAssertEqual(
            text(
                "[[Budget]] [[work/Budget]]", in: "Index.md", moving: "work/Budget.md", to: "old/2027/Budget.md",
                files: ["old/2027/Budget.md"]
            ),
            "[[Budget]] [[2027/Budget]]"
        )
        XCTAssertNil(text(
            "[[Budget]] and [[Nowhere]]", in: "Index.md", moving: "work", to: "job", files: ["job/Budget.md"]
        ))
        XCTAssertEqual(
            text("[[work/Budget]]", in: "Index.md", moving: "work", to: "job", files: ["job/Budget.md"]),
            "[[job/Budget]]"
        )
    }

    func testAnotherPageOfTheNameTakesNoLinkAway() {
        XCTAssertEqual(
            text(
                "[[Budget]]", in: "travel/Index.md", moving: "Money.md", to: "travel/Budget.md",
                files: ["travel/Budget.md", "work/Budget.md"]
            ),
            "[[work/Budget]]"
        )
        XCTAssertEqual(
            text(
                "[[Budget]]", in: "travel/Index.md", moving: nil, to: "travel/Budget.md",
                files: ["travel/Budget.md", "Budget.md"]
            ),
            "[[../Budget]]", "a page from outside the folder"
        )
    }

    func testCodeAndNamesThatALinkCannotHaveStay() {
        XCTAssertNil(text(
            "`[[Budget]]`\n\n```\n[[Budget]]\n```\n", in: "Index.md", moving: "Budget.md", to: "Money.md",
            files: ["Money.md"]
        ))
        XCTAssertNil(text("[[Budget]]", in: "Index.md", moving: "Budget.md", to: "Money [old].md", files: [
            "Money [old].md"
        ]))
        XCTAssertEqual(
            text("[[Budget]] `[[Budget]]`", in: "Index.md", moving: "Budget.md", to: "预算 #1.md", files: [
                "预算 #1.md"
            ]),
            "[[预算 #1]] `[[Budget]]`"
        )
    }

    /// In a random folder, every link leads to the same page as before, and one without
    /// a page does not change.
    func testEveryLinkLeadsToItsPageAfterARandomMove() throws {
        var random = SeededGenerator(state: 20_261_223), changed = 0
        for round in 0..<600 {
            let folders = ["", "a", "b", "a/c", "b/c", "a/b"]
            let names = ["Plan", "Notes", "C#", "Plan 2.1", "预算", "Issue #12"]
            func file() -> String {
                let folder = folders.randomElement(using: &random)!, name = names.randomElement(using: &random)!
                let ending = Int.random(in: 0..<8, using: &random) == 0 ? ".txt" : ".md"
                return (folder.isEmpty ? "" : folder + "/") + name + ending
            }
            let documents = Array(Set((0..<10).map { _ in file() })).sorted()
            // One of the files, or one of the folders.
            let old = (documents + folders.dropFirst().filter { folder in
                documents.contains { $0.hasPrefix(folder + "/") }
            }).randomElement(using: &random)!
            let isFile = documents.contains(old)
            let place = isFile ? file() : ["d", "a/d", "b/Plan", "c"].randomElement(using: &random)!
            guard !documents.contains(place), !documents.contains(where: { $0.hasPrefix(place + "/") }),
                  isFile || !place.hasPrefix(old + "/") else { continue }
            func after(_ path: String) -> String {
                path == old ? place : path.hasPrefix(old + "/") && !isFile ? place + path.dropFirst(old.count) : path
            }
            let targets = (0..<12).map { _ -> String in
                let name = names.randomElement(using: &random)!
                return ["", "", "a/", "b/", "a/c/", "../", "c/"].randomElement(using: &random)!
                    + (Bool.random(using: &random) ? name : name.lowercased())
                    + ["", "", ".md", "#Part"].randomElement(using: &random)!
            }
            let moves = MarkdownWikilinkMoves(
                [.init(from: parts(old), to: parts(place))], documents: documents.map { parts(after($0)) }
            )
            let pages = MarkdownWikilinkPages(documents.map(parts))
            let newPages = MarkdownWikilinkPages(documents.map { parts(after($0)) })
            for document in documents {
                let source = targets.map { "[[\($0)|x]]" }.joined(separator: "\n")
                let result = moves.text(source, ofDocumentAt: parts(after(document))) ?? source
                let written = result.split(separator: "\n").map { String($0.dropFirst(2).dropLast(4)) }
                XCTAssertEqual(written.count, targets.count)
                for (target, new) in zip(targets, written) {
                    let what = "round \(round), \(old) to \(place): in \(document) \(target) became \(new)"
                    if let page = lead(target, in: pages, from: document) {
                        let now = lead(new, in: newPages, from: after(document))
                        XCTAssertTrue(now.map { $0 == (after(page.path), page.heading) } == true, what)
                        if new != target { changed += 1 }
                    } else {
                        XCTAssertEqual(new, target, what)
                    }
                }
            }
            if testRun?.totalFailureCount != 0 { return }
        }
        XCTAssertGreaterThan(changed, 1_000)
    }

    private func lead(
        _ target: String, in pages: MarkdownWikilinkPages, from document: String
    ) -> (path: String, heading: String)? {
        for reading in MarkdownWikilink(target: target)?.readings ?? [] {
            if let page = pages.page(for: reading, from: Array(parts(document).dropLast())) {
                return (page.joined(separator: "/"), reading.heading ?? "")
            }
        }
        return nil
    }
}

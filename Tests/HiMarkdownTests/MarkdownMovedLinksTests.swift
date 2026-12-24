import MarkdownCore
import XCTest
@testable import EditorKit

/// All links of a folder after a file or a folder in it has moved.
final class MarkdownMovedLinksTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/fixture/My Notes")

    private func parts(_ path: String) -> [String] { path.split(separator: "/").map(String.init) }

    private func links(
        _ old: String,
        _ new: String,
        documents: [String],
        ignoresCase: Bool = true
    ) -> MarkdownMovedLinks {
        MarkdownMovedLinks(
            [.init(from: parts(old), to: parts(new))], in: folder, documents: documents.map(parts),
            ignoresCase: ignoresCase
        )
    }

    func testEveryKindOfLinkFollowsARenamedFile() {
        let links = links("work/Budget 2027.md", "work/Money.md", documents: ["work/Money.md", "Index.md"])
        XCTAssertEqual(links.text("""
        [a](work/Budget%202027.md#food "Title") [b](<work/Budget 2027.md>) [[Budget 2027|c]] [d][ref]
        [e](other/Budget%202027.md) [f](https://example.org/work/Budget%202027.md) `work/Budget 2027.md`

        [ref]: ./work/budget%202027.md
        """, ofDocumentAt: ["Index.md"]), """
        [a](work/Money.md#food "Title") [b](<work/Money.md>) [[Money|c]] [d][ref]
        [e](other/Budget%202027.md) [f](https://example.org/work/Budget%202027.md) `work/Budget 2027.md`

        [ref]: work/Money.md
        """)
        XCTAssertNil(links.text("Budget 2027 is a [plan](plan.md)", ofDocumentAt: ["Index.md"]))
    }

    func testPicturesFollowTheirFolder() {
        let links = links("assets", "work/files", documents: ["work/files/About.md", "travel/Index.md"])
        XCTAssertEqual(
            links.text("![x](../assets/map.png) <img src=\"../assets/a b.png\"> ![y](assets/map.png)", ofDocumentAt: [
                "travel", "Index.md"
            ]),
            "![x](../work/files/map.png) <img src=\"../work/files/a%20b.png\"> ![y](assets/map.png)"
        )
        XCTAssertEqual(
            links.text("[out and in](../../My%20Notes/assets/About.md)", ofDocumentAt: ["travel", "Index.md"]),
            "[out and in](../work/files/About.md)"
        )
    }

    /// Its relative links have changed with the move, and mean the new places already.
    func testRelativeLinksOfTheMovedDocumentStay() {
        let links = links("Budget.md", "work/Budget.md", documents: ["work/Budget.md", "work/Index.md", "Index.md"])
        XCTAssertNil(links.text("[me](Budget.md)", ofDocumentAt: ["work", "Budget.md"]))
        XCTAssertEqual(links.text("[it](Budget.md)", ofDocumentAt: ["Index.md"]), "[it](work/Budget.md)")
        XCTAssertNil(links.text("[missing](Budget.md)", ofDocumentAt: ["work", "Index.md"]))
    }

    func testCapitalsMatterOnlyWhereTheDiskTellsThemApart() {
        let source = "[a](budget.md)"
        let documents = ["Money.md", "Index.md"]
        XCTAssertEqual(
            links("Budget.md", "Money.md", documents: documents).text(source, ofDocumentAt: ["Index.md"]),
            "[a](Money.md)"
        )
        XCTAssertNil(
            links("Budget.md", "Money.md", documents: documents, ignoresCase: false)
                .text(source, ofDocumentAt: ["Index.md"])
        )
    }

    /// The new name is the old one for a disk that ignores capitals.
    func testLinksInAFolderThatGetsOtherCapitalsFirst() {
        var moves: MarkdownFolderMoves = [.init(from: ["Trip"], to: ["trip"])]
        moves.add([.init(from: parts("trip/Budget.md"), to: ["Money.md"])])
        let links = MarkdownMovedLinks(
            moves, in: folder, documents: [parts("trip/Plan.md"), ["Money.md"]], ignoresCase: true
        )
        XCTAssertEqual(
            links.text("[b](Budget.md) [c](../trip/Budget.md)", ofDocumentAt: parts("trip/Plan.md")),
            "[b](../Money.md) [c](../Money.md)"
        )
    }

    func testANameWithoutLettersAndOneInChinese() {
        XCTAssertEqual(
            links("--.md", "a.md", documents: ["a.md", "Index.md"]).text("[a](--.md)", ofDocumentAt: ["Index.md"]),
            "[a](a.md)"
        )
        let links = links("预算 1.md", "旅行.md", documents: ["旅行.md", "Index.md"])
        XCTAssertEqual(
            links.text("[a](<预算 1.md>) [b](%E9%A2%84%E7%AE%97%201.md)", ofDocumentAt: ["Index.md"]),
            "[a](<%E6%97%85%E8%A1%8C.md>) [b](%E6%97%85%E8%A1%8C.md)"
        )
    }

    func testTheDocumentsThatChange() {
        let documents = ["Money.md", "a/One.md", "a/Two.md", "Three.md", "Four.md"].map(parts)
        let links = MarkdownMovedLinks(
            [.init(from: ["Budget.md"], to: ["Money.md"])], in: folder, documents: documents, ignoresCase: true
        )
        let texts = ["a/One.md": "[[Budget]]", "a/Two.md": "[b](Budget.md)", "Three.md": "[b](Budget.md)"]
        XCTAssertEqual(
            links.changedDocuments(among: documents) { path in
                let name = path.joined(separator: "/")
                return [texts[name], name == "Four.md" ? "[[Budget]]" : nil].compactMap(\.self)
            },
            [["a", "One.md"], ["Three.md"], ["Four.md"]]
        )
    }

    /// However often files and folders have moved, each is known by its first and its last place.
    func testSeveralMovesCountAsOne() {
        var random = SeededGenerator(state: 20_261_224)
        for round in 0..<500 {
            var moves = MarkdownFolderMoves(), step = 0
            /// By the first place, where the file is now.
            var files = Dictionary(
                uniqueKeysWithValues: ["a/1", "a/2", "a/b/3", "c/4", "5"]
                    .map { (parts($0), parts($0)) }
            )
            var foreign: [[String]] = []
            func pick(_ places: [[String]]) -> [String]? {
                guard let place = places.randomElement(using: &random) else { return nil }
                return Array(place.prefix(Int.random(in: 1...place.count, using: &random)))
            }
            for _ in 0..<Int.random(in: 1...6, using: &random) {
                step += 1
                if Int.random(in: 0..<8, using: &random) == 0 {
                    moves.add([.init(from: nil, to: ["x\(step)"])])
                    foreign.append(["x\(step)"])
                    continue
                }
                guard let old = pick(files.values + foreign) else { continue }
                // Back to where something was, to a new name, or out of the folder.
                var new = pick(Array(files.keys)) ?? []
                let isTaken = (files.values + foreign).contains { $0.starts(with: new) }
                if isTaken || new.starts(with: old) { new = Array(old.dropLast()) + ["n\(step)"] }
                let leaves = Int.random(in: 0..<10, using: &random) == 0
                moves.add([.init(from: old, to: leaves ? nil : new)])
                func moved(_ place: [String]) -> [String]? {
                    guard place.starts(with: old) else { return place }
                    return leaves ? nil : new + place.dropFirst(old.count)
                }
                files = files.compactMapValues(moved)
                foreign = foreign.compactMap(moved)
            }
            for (first, last) in files {
                XCTAssertEqual(moves.formerPlace(of: last), first, "round \(round): \(moves)")
                XCTAssertEqual(moves.place(of: first), last, "round \(round): \(moves)")
            }
            for place in foreign { XCTAssertNil(moves.formerPlace(of: place), "round \(round): \(moves)") }
            XCTAssertTrue(moves.concernLinks || files.allSatisfy { $0.key == $0.value })
            if testRun?.totalFailureCount != 0 { return }
        }
        var moves: MarkdownFolderMoves = [.init(from: ["a"], to: ["b"])]
        XCTAssertTrue(moves.concernLinks)
        XCTAssertEqual(moves.newNames, ["b"])
        moves.add([.init(from: ["b"], to: ["a"])])
        XCTAssertFalse(moves.concernLinks, "it is back")
    }

    /// Somebody deletes a file that has moved, and another one gets its place.
    func testAPlaceThatIsFreeAgain() {
        var moves: MarkdownFolderMoves = [.init(from: ["a.md"], to: ["b.md"])]
        moves.add([.init(from: ["c.md"], to: ["b.md"])])
        XCTAssertEqual(moves.formerPlace(of: ["b.md"]), ["c.md"])
        XCTAssertEqual(moves.place(of: ["c.md"]), ["b.md"])
        XCTAssertEqual(moves.place(of: ["a.md"]), ["a.md"])
    }

    /// Documents that link to each other move together, one after the other or back. Their own
    /// links change with each move, and the others at the end.
    func testRelativeLinksAfterSeveralSteps() throws {
        var random = SeededGenerator(state: 20_261_225), changed = 0
        for round in 0..<400 {
            /// Where each file is now, by its first place, which is also what is written about it.
            var files = Dictionary(uniqueKeysWithValues: ["a/1.md", "a/2.md", "a/b/3.md", "c/4.md", "5.md"].map {
                ($0, parts($0))
            })
            func url(_ place: [String]) -> URL { place.reduce(folder) { $0.appendingPathComponent($1) } }
            func link(from document: [String], to place: [String]) -> String {
                (document.dropLast().map { _ in ".." } + place).joined(separator: "/")
            }
            var texts = files.mapValues { place in
                files.sorted { $0.key < $1.key }.map { "[\($0.key)](\(link(from: place, to: $0.value)))" }
                    .joined(separator: " ")
            }
            var moves = MarkdownFolderMoves(), names = 0
            for _ in 0..<Int.random(in: 1...4, using: &random) {
                var step: [MarkdownFolderMove] = []
                for _ in 0..<Int.random(in: 1...3, using: &random) {
                    let place = files.values.sorted { $0.lexicographicallyPrecedes($1) }.randomElement(using: &random)!
                    let old = Array(place.prefix(Int.random(in: 1...place.count, using: &random)))
                    guard !step.contains(where: {
                        $0.from!.starts(with: old) || old.starts(with: $0.from!) || $0.to!.starts(with: old)
                    }) else { continue }
                    names += 1
                    let isFile = old == place, name = isFile ? "n\(names).md" : "n\(names)"
                    // Beside another file, but not in a folder that moves with this step.
                    let parent = files.values.map { Array($0.dropLast()) }.sorted { $0.count < $1.count }
                        .filter { parent in
                            !parent.starts(with: old) && !step.contains { parent.starts(with: $0.from!) }
                        }.randomElement(using: &random) ?? []
                    step.append(.init(from: old, to: parent + [name]))
                }
                func moved(_ place: [String]) -> [String]? {
                    step.first { place.starts(with: $0.from!) }.map { $0.to! + place.dropFirst($0.from!.count) }
                }
                let after = files.mapValues { moved($0) ?? $0 }
                let isThere = Set(after.values.map { url($0).standardizedFileURL.path })
                for (file, place) in files {
                    guard let new = moved(place) else { continue }
                    texts[file] = MarkdownRelativeReferenceRebaser.rebase(
                        texts[file]!, from: url(place), to: url(new),
                        relocatedTarget: { moved(self.names($0)).map(url) },
                        isMissing: {
                            !isThere.contains($0.path) && !moves.leads(elsewhere: self.names($0), fromLinkIn: place)
                        }
                    )
                }
                files = after
                moves.add(step)
            }
            let links = MarkdownMovedLinks(moves, in: folder, documents: Array(files.values), ignoresCase: true)
            for (file, place) in files {
                let old = texts[file]!, new = links.text(old, ofDocumentAt: place) ?? old
                if new != old { changed += 1 }
                for match in new.matches(of: /\[(.*?)\]\((.*?)\)/) {
                    let target = url(place).deletingLastPathComponent().appendingPathComponent(String(match.2))
                    XCTAssertEqual(
                        self.names(target), files[String(match.1)],
                        "round \(round): \(file) at \(place), \(old) became \(new) after \(moves)"
                    )
                }
            }
            if testRun?.totalFailureCount != 0 { return }
        }
        XCTAssertGreaterThan(changed, 200)
    }

    /// The names on the way from the folder.
    private func names(_ url: URL) -> [String] {
        Array(url.standardizedFileURL.pathComponents.dropFirst(folder.pathComponents.count))
    }
}

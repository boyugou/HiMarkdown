import EditorKit
import MarkdownCore
import XCTest

/// When there is a list of names, and what is in it, without an editor.
@MainActor
final class WikilinkCompletionTests: XCTestCase {
    private let completion = MarkdownWikilinkCompletion()
    private var files = ["Index.md", "Budget.md", "travel/Bus.md", "C#.md"]
    private var texts = ["Budget.md": "# Money\n\n## Food\n\n## Rent\n"]
    private var loads = 0

    override func setUp() async throws {
        completion.loadNames = { [unowned self] in
            loads += 1
            return .init(
                search: MarkdownWikilinkSearch(files.map { $0.split(separator: "/").map(String.init) }),
                directory: [], document: ["Index.md"], recent: [["Budget.md"]]
            )
        }
        completion.loadText = { [unowned self] in texts[$0.joined(separator: "/")] }
    }

    private var titles: [String] { completion.suggestions.map(\.title) }

    /// `‸` is the caret.
    private func write(_ marked: String, isWriting: Bool = true) {
        let caret = (marked as NSString).range(of: "‸").location
        completion.update(
            source: marked.replacingOccurrences(of: "‸", with: "") as NSString, caret: caret, isWriting: isWriting
        )
    }

    private func waitForList(_ expected: [String], line: UInt = #line) async throws {
        for _ in 0..<200 where titles != expected { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(titles, expected, line: line)
    }

    func testTheListFollowsWhatIsWritten() async throws {
        write("[‸")
        XCTAssertFalse(completion.isActive)
        write("[[‸]]")
        XCTAssertNil(completion.location, "the folder is not read yet")
        try await waitForList(["Budget", "C#", "Bus"])
        write("[[bu‸]]")
        XCTAssertEqual(titles, ["Budget", "Bus"])
        XCTAssertEqual(completion.location, 2)
        completion.moveSelection(by: 1)
        XCTAssertEqual(completion.selection, 1)
        XCTAssertEqual(completion.edit()?.replacementString, "Bus")
        completion.moveSelection(by: 1)
        XCTAssertEqual(completion.selection, 0, "round to the first")
        completion.moveSelection(by: 1)
        write("[[bud‸]]")
        XCTAssertEqual(completion.selection, 0, "another list starts at the top")
        write("[[budx‸]]")
        XCTAssertNil(completion.location)
        XCTAssertNil(completion.edit())
        write("[[bud‸]]")
        XCTAssertEqual(titles, ["Budget"])
        write("[[Budget]]‸")
        XCTAssertFalse(completion.isActive)
        XCTAssertEqual(titles, [])
    }

    func testOnlyWritingOpensTheList() async throws {
        write("[[bu‸]]", isWriting: false)
        XCTAssertFalse(completion.isActive, "a click into a link")
        write("[[bu‸]]")
        try await waitForList(["Budget", "Bus"])
        write("[[b‸u]]", isWriting: false)
        XCTAssertEqual(titles, ["Budget", "Bus"], "the caret moves inside the name")
        write("[[bu]] ‸", isWriting: false)
        XCTAssertFalse(completion.isActive)
    }

    func testAListThatWasClosedStaysClosedForThisLink() async throws {
        write("[[bu‸")
        try await waitForList(["Budget", "Bus"])
        completion.dismiss()
        XCTAssertEqual(titles, [])
        write("[[bud‸")
        XCTAssertFalse(completion.isActive)
        write("[[bud and [[bu‸")
        try await waitForList(["Budget", "Bus"])
        completion.dismiss()
        write("[[bud and‸ [[bu", isWriting: false)
        write("[[bud and [[bu‸")
        XCTAssertTrue(completion.isActive, "back in the link after the caret was elsewhere")
    }

    func testHeadingsOfThisDocumentAndOfAnotherPage() async throws {
        write("# One\n\n## Two\n\n[[#‸]]")
        XCTAssertEqual(titles, ["One", "Two"], "needs no folder")
        write("# One\n\n## Two\n\n[[#t‸]]")
        XCTAssertEqual(titles, ["Two"])
        completion.close()

        write("[[budget#‸")
        try await waitForList(["Money", "Food", "Rent"])
        write("[[budget#fo‸")
        XCTAssertEqual(titles, ["Food"])
        XCTAssertEqual(completion.edit()?.replacementString, "Food]]")
        write("[[c#‸")
        try await waitForList(["C#"])
        write("[[gone#fo‸")
        try await waitForList([])
    }

    func testTheFolderIsReadAgainForEachLink() async throws {
        write("[[bu‸")
        try await waitForList(["Budget", "Bus"])
        write("[[Budget]] ‸")
        files.append("Buffer.md")
        write("[[Budget]] [[bu‸")
        XCTAssertEqual(titles, ["Budget", "Bus"], "at once what was known")
        try await waitForList(["Budget", "Buffer", "Bus"])
        XCTAssertEqual(loads, 2)
        completion.reset()
        write("[[bu‸")
        XCTAssertEqual(titles, [], "another document can be in another folder")
    }
}

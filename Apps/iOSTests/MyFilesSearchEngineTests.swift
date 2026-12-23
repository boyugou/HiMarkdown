import XCTest
@testable import HiMarkdowniOS

/// Verifies the My Files search: name and content matching (case/diacritic
/// insensitive), recursion into subfolders, ordering (names before content),
/// snippet extraction, and cancellation.
final class MyFilesSearchEngineTests: XCTestCase {
    private var root: URL!
    private let engine = MyFilesSearchEngine()

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("myfiles-search-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try write("Project Notes.md", "An outline about widgets and gears.")
        try write("Grocery.md", "flour, sugar, eggs")
        try makeFolder("Archive")
        try write("Archive/Old Plan.md", "This idea is deprecated now.")
        try write("Café.md", "espresso notes")
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func write(_ relativePath: String, _ contents: String) throws {
        let url = root.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: url)
    }

    private func makeFolder(_ name: String) throws {
        try FileManager.default.createDirectory(
            at: root.appendingPathComponent(name),
            withIntermediateDirectories: true
        )
    }

    func testEmptyQueryReturnsNothing() {
        XCTAssertTrue(engine.search("   ", in: [root]).isEmpty)
    }

    func testNameMatch() {
        let names = engine.search("grocery", in: [root]).map(\.item.displayName)
        XCTAssertEqual(names, ["Grocery"])
    }

    func testContentMatchCarriesSnippet() {
        let results = engine.search("flour", in: [root])
        XCTAssertEqual(results.map(\.item.displayName), ["Grocery"])
        XCTAssertEqual(results.first?.snippet, "flour, sugar, eggs")
    }

    func testSmallResultLimitReturnsTheFirstFilenameEvenAmongManyBodyHits() throws {
        for n in 0..<12 { try write("Notes \(n).md", "roadmap") }
        for n in (0..<8).reversed() { try write("Roadmap \(n).md", "draft") }
        let hits = engine.search("roadmap", in: [root], limit: 2)
        XCTAssertEqual(hits.map(\.item.displayName), ["Roadmap 0", "Roadmap 1"])
        XCTAssertTrue(hits.allSatisfy { $0.match == nil })
        XCTAssertTrue(engine.search("roadmap", in: [root], limit: 0).isEmpty)
    }

    func testLongQueryRemainsInThePreviewAndMarkdownCanBeSearchedLiterally() throws {
        let query = String(repeating: "备忘", count: 48)
        try write("Long.md", String(repeating: "a ", count: 100) + query + " last")
        XCTAssertTrue(try XCTUnwrap(engine.search(query, in: [root]).first?.snippet).contains(query))
        try write("Markers.md", "- [x] Check this")
        XCTAssertEqual(engine.search("[x]", in: [root]).first?.snippet, "[x] Check this")
    }

    func testPreviewIncludesALateMatchAndKeepsEmojiWhole() throws {
        let marker = "👩🏽‍💻 Café 备忘"
        let line = String(repeating: "📝 note ", count: 60) + marker + String(repeating: " more", count: 30)
        try write("Long.md", "## Heading\n\n" + line)
        let preview = try XCTUnwrap(engine.search("cafe 备忘", in: [root]).first?.snippet)
        XCTAssertTrue(preview.contains(marker))
        XCTAssertTrue(preview.hasPrefix("…"))
        XCTAssertTrue(preview.hasSuffix("…"))
        XCTAssertLessThanOrEqual(preview.count, 102)
    }

    func testSearchReadsTheSameEncodingsAndLineEndingsAsTheEditor() throws {
        let line = "## 中文 Café 📝"
        let text = "First\r\n" + line + "\rLast"
        for (i, codec) in [String.Encoding.utf16, .utf32].enumerated() {
            let url = root.appendingPathComponent("Encoded-\(i).md")
            try XCTUnwrap(text.data(using: codec)).write(to: url)
        }
        XCTAssertEqual(engine.search("中文 cafe", in: [root]).compactMap(\.snippet), ["中文 Café 📝", "中文 Café 📝"])
    }

    func testDiacriticAndCaseInsensitiveName() {
        XCTAssertEqual(engine.search("cafe", in: [root]).map(\.item.displayName), ["Café"])
    }

    func testRecursesIntoSubfolders() {
        let results = engine.search("deprecated", in: [root])
        XCTAssertEqual(results.map(\.item.displayName), ["Old Plan"])
        XCTAssertTrue(results.first?.snippet?.contains("deprecated") ?? false)
    }

    func testSnippetStripsLeadingBlockMarkersForProse() {
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "## Lists and tasks"), "Lists and tasks")
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "> a quote here"), "a quote here")
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "- buy milk"), "buy milk")
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "- [x] done thing"), "done thing")
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "3) third"), "third")
        // A hyphen/number that isn't a marker is left intact.
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "-5 degrees"), "-5 degrees")
        XCTAssertEqual(MyFilesSearchEngine.strippingLeadingMarker(from: "1.5x faster"), "1.5x faster")
    }

    func testFolderNameMatches() {
        let results = engine.search("archive", in: [root])
        XCTAssertEqual(results.map(\.item.displayName), ["Archive"])
        XCTAssertTrue(results.first?.item.isDirectory ?? false)
    }

    func testNameMatchesOrderBeforeContentMatches() throws {
        // "notes" matches "Project Notes" by name and "Café" by content.
        let results = engine.search("notes", in: [root])
        let names = results.map(\.item.displayName)
        XCTAssertEqual(names.first, "Project Notes", "a name match should sort ahead of a content match")
        XCTAssertTrue(names.contains("Café"))
        // The name match has no snippet; the content match does.
        XCTAssertNil(results.first { $0.item.displayName == "Project Notes" }?.snippet)
        XCTAssertNotNil(results.first { $0.item.displayName == "Café" }?.snippet)
    }

    func testCancellationReturnsEmpty() {
        XCTAssertTrue(engine.search("flour", in: [root], isCancelled: { true }).isEmpty)
    }

    @MainActor
    func testRefreshingTheFolderRemovesAnObsoleteBodyHit() async throws {
        let browser = MyFilesViewController(directory: root, isRoot: false)
        browser.loadViewIfNeeded()
        let search = try XCTUnwrap(browser.navigationItem.searchController)
        search.searchBar.text = "flour"
        browser.updateSearchResults(for: search)
        func waitForSnapshot(_ ready: () -> Bool) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(5)
            while !ready(), clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            XCTAssertTrue(ready())
        }
        try await waitForSnapshot { browser.dataSource.snapshot().itemIdentifiers.map(\.displayName) == ["Grocery"] }
        try write("Grocery.md", "eggs")
        browser.reload(animated: false)
        try await waitForSnapshot { browser.dataSource.snapshot().sectionIdentifiers == [.noResults("flour")] }
        XCTAssertEqual(search.searchBar.text, "flour")
        search.searchBar.text = ""
        browser.updateSearchResults(for: search)
        XCTAssertFalse(browser.isSearching)
        XCTAssertTrue(browser.dataSource.snapshot().itemIdentifiers.contains { $0.displayName == "Grocery" })
    }

    func testSearchNearTheEndOfALongFileBenchmark() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["HIMARKDOWN_RUN_BENCHMARKS"] == "1")
        let text = String(repeating: "项目笔记 📝 This paragraph tracks tasks, dates, and open questions.\n", count: 9_000)
            + "\n## Closing observation"
        try write("Journal.md", text)
        let query = "closing observation"
        XCTAssertEqual(engine.search(query, in: [root]).first?.snippet, "Closing observation")
        var times: [Double] = []
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            let results = engine.search(query, in: [root])
            times.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            XCTAssertEqual(results.first?.item.displayName, "Journal")
        }
        print("FILES_SEARCH bytes=\(text.utf8.count) lines=9002 samples=5 median_ms=\(times.sorted()[2])")
    }
}

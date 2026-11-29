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
        try FileManager.default.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: true)
    }

    func testEmptyQueryReturnsNothing() {
        XCTAssertTrue(engine.search("   ", in: root).isEmpty)
    }

    func testNameMatch() {
        let names = engine.search("grocery", in: root).map(\.item.displayName)
        XCTAssertEqual(names, ["Grocery"])
    }

    func testContentMatchCarriesSnippet() {
        let results = engine.search("flour", in: root)
        XCTAssertEqual(results.map(\.item.displayName), ["Grocery"])
        XCTAssertEqual(results.first?.snippet, "flour, sugar, eggs")
    }

    func testDiacriticAndCaseInsensitiveName() {
        XCTAssertEqual(engine.search("cafe", in: root).map(\.item.displayName), ["Café"])
    }

    func testRecursesIntoSubfolders() {
        let results = engine.search("deprecated", in: root)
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
        let results = engine.search("archive", in: root)
        XCTAssertEqual(results.map(\.item.displayName), ["Archive"])
        XCTAssertTrue(results.first?.item.isDirectory ?? false)
    }

    func testNameMatchesOrderBeforeContentMatches() throws {
        // "notes" matches "Project Notes" by name and "Café" by content.
        let results = engine.search("notes", in: root)
        let names = results.map(\.item.displayName)
        XCTAssertEqual(names.first, "Project Notes", "a name match should sort ahead of a content match")
        XCTAssertTrue(names.contains("Café"))
        // The name match has no snippet; the content match does.
        XCTAssertNil(results.first { $0.item.displayName == "Project Notes" }?.snippet)
        XCTAssertNotNil(results.first { $0.item.displayName == "Café" }?.snippet)
    }

    func testCancellationReturnsEmpty() {
        XCTAssertTrue(engine.search("flour", in: root, isCancelled: { true }).isEmpty)
    }
}

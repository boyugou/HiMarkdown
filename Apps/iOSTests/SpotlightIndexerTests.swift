import CoreSpotlight
import XCTest
@testable import HiMarkdowniOS

/// Verifies the Core Spotlight item building and the tapped-result routing:
/// excerpts read as prose, items are keyed by file path, the walk finds nested
/// documents, and a Spotlight activity yields the document path to reopen.
final class SpotlightIndexerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("spotlight-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testExcerptStripsHeadingMarkersAndJoinsLines() {
        XCTAssertEqual(
            SpotlightIndexer.excerpt(from: "# Title\n\nSome body text."),
            "Title Some body text."
        )
    }

    func testExcerptClipsToLimit() {
        let long = String(repeating: "word ", count: 100)
        let excerpt = SpotlightIndexer.excerpt(from: long, limit: 40)
        XCTAssertLessThanOrEqual(excerpt.count, 41)
        XCTAssertTrue(excerpt.hasSuffix("\u{2026}"))
    }

    func testMakeItemUsesNameAndPathIdentity() {
        let url = root.appendingPathComponent("Project Notes.md")
        let item = SpotlightIndexer.makeItem(for: url, contents: "# Project\n\nDetails.")
        XCTAssertEqual(item.uniqueIdentifier, url.path)
        XCTAssertEqual(item.domainIdentifier, SpotlightIndexer.domainIdentifier)
        XCTAssertEqual(item.attributeSet.title, "Project Notes")
        XCTAssertEqual(item.attributeSet.contentDescription, "Project Details.")
    }

    func testBuildItemsFindsDocumentsInEveryFolder() throws {
        try Data("a".utf8).write(to: root.appendingPathComponent("a.md"))
        let sub = root.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        try Data("b".utf8).write(to: sub.appendingPathComponent("b.md"))
        try Data("c".utf8).write(to: root.appendingPathComponent("c.txt"))
        try Data("d".utf8).write(to: root.appendingPathComponent("d.png"))

        let names = Set(
            SpotlightIndexer.buildItems(root: root)
                .map { URL(fileURLWithPath: $0.uniqueIdentifier).lastPathComponent }
        )
        XCTAssertEqual(names, ["a.md", "b.md", "c.txt"])
    }

    func testDocumentPathFromSpotlightActivity() {
        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: "/docs/Note.md"]
        XCTAssertEqual(SpotlightIndexer.documentPath(from: activity), "/docs/Note.md")

        let other = NSUserActivity(activityType: "com.himarkdown.other")
        XCTAssertNil(SpotlightIndexer.documentPath(from: other))
    }
}

import XCTest
@testable import HiMarkdowniOS

/// Verifies the first-launch welcome seeding: the document is written once, is
/// not re-seeded or resurrected after deletion, and its body carries the
/// showcase content intact (the `\\`-continuation joins and escaped math must
/// survive into the on-disk Markdown).
@MainActor
final class WelcomeDocumentTests: XCTestCase {
    private var tempRoot: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var savedLastOpened: String?

    override func setUpWithError() throws {
        tempRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("welcome-seed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        suiteName = "test.welcome.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        savedLastOpened = EditorPreferenceStore.lastOpenedDocument
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: tempRoot)
        defaults.removePersistentDomain(forName: suiteName)
        EditorPreferenceStore.lastOpenedDocument = savedLastOpened
    }

    func testSeedsOnFirstLaunch() throws {
        let url = WelcomeDocument.seedIfFirstLaunch(into: tempRoot, defaults: defaults)
        let seeded = try XCTUnwrap(url, "first launch should seed a welcome document")
        XCTAssertTrue(FileManager.default.fileExists(atPath: seeded.path))
        let written = try String(contentsOf: seeded, encoding: .utf8)
        XCTAssertEqual(written, WelcomeDocument.body, "on-disk content should equal the body verbatim")
        XCTAssertEqual(seeded.lastPathComponent, WelcomeDocument.fileName)
    }

    func testDoesNotReseedAfterFirstLaunch() {
        XCTAssertNotNil(WelcomeDocument.seedIfFirstLaunch(into: tempRoot, defaults: defaults))
        XCTAssertNil(
            WelcomeDocument.seedIfFirstLaunch(into: tempRoot, defaults: defaults),
            "the flag should suppress a second seed"
        )
        let mdCount = (try? FileManager.default.contentsOfDirectory(atPath: tempRoot.path))?
            .filter { $0.hasSuffix(".md") }.count ?? 0
        XCTAssertEqual(mdCount, 1)
    }

    func testDoesNotResurrectADeletedWelcome() throws {
        let url = try XCTUnwrap(WelcomeDocument.seedIfFirstLaunch(into: tempRoot, defaults: defaults))
        try FileManager.default.removeItem(at: url)
        XCTAssertNil(WelcomeDocument.seedIfFirstLaunch(into: tempRoot, defaults: defaults))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: url.path),
            "a deleted welcome must stay deleted"
        )
    }

    func testBodyCarriesShowcaseContentIntact() {
        let body = WelcomeDocument.body
        // Prose joins from the `\`-continuations land without gluing words.
        XCTAssertTrue(body.contains("exactly what you see"))
        XCTAssertTrue(body.contains("stands on its own:"))
        XCTAssertFalse(body.contains("exactlywhat"), "a continuation join dropped a space")
        // Each showcased construct survives.
        XCTAssertTrue(body.contains("[link](https://github.com/boyugou/HiMarkdown)"))
        XCTAssertTrue(body.contains("- [x] Open Hi Markdown"))
        XCTAssertTrue(body.contains("```swift"))
        XCTAssertTrue(body.contains("| Feature   | Where it shows  |"))
        // Math backslashes are single (escaped `\\` in source -> one `\` on disk).
        XCTAssertTrue(body.contains("$e^{i\\pi} + 1 = 0$"))
        XCTAssertTrue(body.contains("\\int_0^1 x^2 \\, dx = \\frac{1}{3}"))
    }
}

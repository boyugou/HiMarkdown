import MarkdownCore
import XCTest
@testable import HiMarkdowniOS

/// The welcome document is written once, never returns after deletion, and has the same
/// parts in every language.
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

    /// Each language asks for the same three actions and keeps the same constructs.
    func testEveryTranslationHasTheSameParts() throws {
        let folders = try XCTUnwrap(Bundle.main.urls(forResourcesWithExtension: "lproj", subdirectory: nil))
        let files = folders.map { $0.appendingPathComponent("Welcome.markdown") }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        XCTAssertGreaterThan(files.count, 1)
        for file in files {
            let body = try String(contentsOf: file, encoding: .utf8)
            let kinds = MarkdownParser().parse(body).blocks.map(\.kind)
            let place = file.deletingLastPathComponent().lastPathComponent
            XCTAssertEqual(kinds.filter { if case .taskListItem = $0 { true } else { false } }.count, 3, place)
            XCTAssertEqual(kinds.filter { if case .heading = $0 { true } else { false } }.count, 3, place)
            XCTAssertTrue(body.contains("](https://github.com/boyugou/HiMarkdown)"), place)
            XCTAssertTrue(body.contains("```swift\n"), place)
            XCTAssertTrue(body.contains("$e^{i\\pi} + 1 = 0$"), place)
            XCTAssertTrue(body.contains("\\int_0^1 x^2 \\, dx = \\frac{1}{3}"), place)
        }
    }
}

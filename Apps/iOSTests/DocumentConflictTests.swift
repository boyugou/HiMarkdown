import XCTest
@testable import HiMarkdowniOS

/// Two devices changed one document. Nothing is lost before the person decides.
@MainActor
final class DocumentConflictTests: XCTestCase {
    private final class ConflictedDocument: MarkdownUIDocument, @unchecked Sendable {
        var versions: [OtherDocumentVersion] = []
        private(set) var forgotten = false
        override var documentState: UIDocument.State {
            versions.isEmpty ? super.documentState : super.documentState.union(.inConflict)
        }

        override func otherVersions() -> [OtherDocumentVersion] { versions }
        override func forgetOtherVersions() { forgotten = true; versions = [] }
    }

    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func open(_ versions: [OtherDocumentVersion]) async throws -> (EditorViewController, ConflictedDocument) {
        let url = root.appendingPathComponent("Plan.md")
        try Data("Written on the phone".utf8).write(to: url)
        let document = ConflictedDocument(fileURL: url)
        document.versions = versions
        let host = EditorViewController(document: document)
        host.loadViewIfNeeded()
        host.viewWillAppear(false)
        let deadline = ContinuousClock.now + .seconds(5)
        while !host.isDocumentReady, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        return (host, document)
    }

    private let other = OtherDocumentVersion(
        contents: Data("Written on the Mac".utf8), date: Date(timeIntervalSince1970: 0), device: "Desk: Mac"
    )

    private func close(_ host: EditorViewController) async {
        _ = await withCheckedContinuation { done in host.flushAndCloseDocument { done.resume(returning: $0) } }
    }

    func testNothingIsThrownAwayBeforeTheDecision() async throws {
        let (host, document) = try await open([other])
        host.askAboutConflictIfNeeded()
        await close(host)
        XCTAssertFalse(document.forgotten)
    }

    func testKeepingBothWritesTheOtherVersionBesideTheDocument() async throws {
        let (host, document) = try await open([other, other])
        try host.keepAllVersions(document.versions)
        XCTAssertTrue(document.forgotten)
        XCTAssertEqual(host.controller.source, "Written on the phone")
        await close(host)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: root.path).sorted(),
            ["Plan (Desk Mac) 2.md", "Plan (Desk Mac).md", "Plan.md"]
        )
        XCTAssertEqual(
            try Data(contentsOf: root.appendingPathComponent("Plan (Desk Mac).md")), Data("Written on the Mac".utf8)
        )
    }

    func testTheOtherVersionReplacesTheTextAndUndoBringsItBack() async throws {
        let (host, document) = try await open([other])
        try host.adopt(other)
        XCTAssertTrue(document.forgotten)
        XCTAssertEqual(host.controller.source, "Written on the Mac")
        host.controller.textView.undoManager?.undo()
        XCTAssertEqual(host.controller.source, "Written on the phone")
        host.controller.textView.undoManager?.redo()
        await close(host)
        XCTAssertEqual(
            try String(contentsOf: root.appendingPathComponent("Plan.md"), encoding: .utf8), "Written on the Mac"
        )
    }

    func testAnUnreadableVersionIsNeverForgotten() async throws {
        let (host, document) = try await open([other])
        let broken = OtherDocumentVersion(contents: Data([0x41, 0xFF]), date: nil, device: nil)
        XCTAssertThrowsError(try host.adopt(broken))
        XCTAssertFalse(document.forgotten)
        XCTAssertEqual(host.controller.source, "Written on the phone")
        await close(host)
    }
}

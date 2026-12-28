import XCTest
@testable import HiMarkdowniOS

/// Two devices changed one document. Nothing is lost before the person decides, and the
/// other version goes away only after the text that stays is in the file.
@MainActor
final class DocumentConflictTests: XCTestCase {
    private final class ConflictedDocument: MarkdownUIDocument, @unchecked Sendable {
        var versions: [OtherDocumentVersion] = []
        var refusesToSave = false
        private(set) var fileWhenForgotten: String?
        override var documentState: UIDocument.State {
            versions.isEmpty ? super.documentState : super.documentState.union(.inConflict)
        }

        override func otherVersions() async -> [OtherDocumentVersion]? { versions }
        override func forget(_ settled: [OtherDocumentVersion]) async {
            fileWhenForgotten = try? String(contentsOf: fileURL, encoding: .utf8)
            versions.removeAll(where: settled.contains)
        }

        override func writeContents(
            _ contents: Any, andAttributes attributes: [AnyHashable: Any]? = nil, safelyTo url: URL,
            for operation: UIDocument.SaveOperation
        ) throws {
            if refusesToSave { throw CocoaError(.fileWriteOutOfSpace) }
            try super.writeContents(contents, andAttributes: attributes, safelyTo: url, for: operation)
        }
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
        let deadline = ContinuousClock.now + .seconds(10)
        while !host.isDocumentReady, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        return (host, document)
    }

    private func version(
        _ text: String,
        from device: String? = "Desk: Mac",
        at place: Int = 1
    ) -> OtherDocumentVersion {
        OtherDocumentVersion(
            contents: Data(text.utf8), date: Date(timeIntervalSince1970: 0), device: device,
            storage: root.appendingPathComponent("version-\(place)")
        )
    }

    private func close(_ host: EditorViewController) async {
        _ = await withCheckedContinuation { done in host.flushAndCloseDocument { done.resume(returning: $0) } }
    }

    private var file: String? { try? String(contentsOf: root.appendingPathComponent("Plan.md"), encoding: .utf8) }

    func testNothingIsThrownAwayBeforeTheDecision() async throws {
        let (host, document) = try await open([version("Written on the Mac")])
        host.askAboutVersionsIfNeeded()
        await close(host)
        XCTAssertNil(document.fileWhenForgotten)
        XCTAssertEqual(document.versions.count, 1)
    }

    func testKeepingBothWritesTheOtherVersionBesideTheDocument() async throws {
        let (host, document) = try await open([
            version("Written on the Mac"), version("Written on the Mac", at: 2)
        ])
        try await host.settle(.both, document.versions)
        XCTAssertTrue(document.versions.isEmpty)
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
        let (host, document) = try await open([version("Written on the Mac")])
        try await host.settle(.other, document.versions)
        XCTAssertEqual(
            document.fileWhenForgotten,
            "Written on the Mac",
            "the file had the text before the version went"
        )
        XCTAssertEqual(host.controller.source, "Written on the Mac")
        host.controller.textView.undoManager?.undo()
        XCTAssertEqual(host.controller.source, "Written on the phone")
        host.controller.textView.undoManager?.redo()
        await close(host)
        XCTAssertEqual(file, "Written on the Mac")
    }

    func testAVersionThatArrivesDuringTheQuestionStays() async throws {
        let (host, document) = try await open([version("Written on the Mac")])
        let shown = document.versions
        document.versions.append(version("Written on the iPad", from: "iPad", at: 2))
        try await host.settle(.this, shown)
        XCTAssertEqual(document.versions.map(\.device), ["iPad"])
        await close(host)
    }

    func testAnUnreadableVersionIsNeverForgotten() async throws {
        let (host, document) = try await open([])
        document.versions = [OtherDocumentVersion(
            contents: Data([0x41, 0xFF]), storage: root.appendingPathComponent("version")
        )]
        do {
            try await host.settle(.other, document.versions)
            XCTFail("text that cannot be read was taken")
        } catch {}
        XCTAssertEqual(document.versions.count, 1)
        XCTAssertEqual(host.controller.source, "Written on the phone")
        await close(host)
    }

    func testAFailedSaveForgetsNothing() async throws {
        let (host, document) = try await open([version("Written on the Mac")])
        for choice in [EditorViewController.VersionChoice.this, .other, .both] {
            document.refusesToSave = true
            do {
                try await host.settle(choice, document.versions)
                XCTFail("\(choice) ended the conflict without saving")
            } catch {}
            XCTAssertEqual(document.versions.count, 1, "\(choice)")
        }
        document.refusesToSave = false
        await close(host)
    }
}

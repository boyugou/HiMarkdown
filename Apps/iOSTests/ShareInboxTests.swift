import XCTest
@testable import HiMarkdowniOS

final class ShareInboxTests: XCTestCase {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func publish(_ directory: URL, _ manifest: ShareInboxManifest) throws -> URL {
        let documents = directory.deletingLastPathComponent().appendingPathComponent("Documents")
        try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
        return try ShareInboxOutput(directory: directory, root: documents).write(manifest)
    }

    func testWrittenTextItemIsPending() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        try ShareInboxWriter.write(
            kind: .text, payload: Data("hello".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: nil, sourceApp: "Notes", createdAt: Date(),
            into: root
        )

        let pending = ShareInboxDrain.pendingItems(in: root)
        XCTAssertEqual(pending.count, 1)
        XCTAssertEqual(pending.first?.manifest.kind, .text)
        XCTAssertEqual(pending.first?.manifest.sourceApp, "Notes")
    }

    func testPayloadOnlyDirectoryWithoutManifestIsNotPending() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let incomplete = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: incomplete, withIntermediateDirectories: true)
        try Data("partial".utf8).write(to: incomplete.appendingPathComponent("payload.md"))

        XCTAssertTrue(ShareInboxDrain.pendingItems(in: root).isEmpty)
    }

    func testDrainTextUsesTheFirstHeadingAsTheBaseName() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = try ShareInboxWriter.write(
            kind: .text, payload: Data("# Meeting Notes\n\nBody text".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: nil, sourceApp: nil, createdAt: Date(),
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), "# Meeting Notes\n\nBody text")
        XCTAssertEqual(document.deletingPathExtension().lastPathComponent, "Meeting Notes")
    }

    func testDrainTextWithNoHeadingFallsBackToSuggestedTitle() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = try ShareInboxWriter.write(
            kind: .text, payload: Data("just a plain paragraph".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: "Quick note", sourceApp: nil, createdAt: Date(),
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertEqual(document.deletingPathExtension().lastPathComponent, "Quick note")
    }

    func testDrainTextWithNoHeadingOrTitleFallsBackToADatedDefault() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let createdAt = Date()
        let directory = try ShareInboxWriter.write(
            kind: .text, payload: Data("just a plain paragraph".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: nil, sourceApp: nil, createdAt: createdAt,
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertTrue(
            document.deletingPathExtension().lastPathComponent.hasPrefix("Shared "),
            "expected a dated fallback, got \(document.deletingPathExtension().lastPathComponent)"
        )
    }

    func testDrainMarkdownFileLandsVerbatim() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let source = "# From Another App\n\n- one\n- two\n"
        let directory = try ShareInboxWriter.write(
            kind: .markdownFile, payload: Data(source.utf8), payloadFileExtension: "md",
            urlString: nil, suggestedTitle: nil, sourceApp: nil, createdAt: Date(),
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertEqual(
            try String(contentsOf: document, encoding: .utf8),
            source,
            "source fidelity: shared .md content must land verbatim"
        )
    }

    func testDrainURLWithATitleUsesItAsTheLinkText() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = try ShareInboxWriter.write(
            kind: .url, payload: nil, payloadFileExtension: nil,
            urlString: "https://example.com/article", suggestedTitle: "An Interesting Article",
            sourceApp: "Safari", createdAt: Date(), into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertEqual(
            try String(contentsOf: document, encoding: .utf8),
            "[An Interesting Article](https://example.com/article)\n"
        )
        XCTAssertEqual(document.deletingPathExtension().lastPathComponent, "An Interesting Article")
    }

    func testDrainURLWithoutATitleFallsBackToTheLiteralHostAndPath() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let directory = try ShareInboxWriter.write(
            kind: .url, payload: nil, payloadFileExtension: nil,
            urlString: "https://example.com/article", suggestedTitle: nil,
            sourceApp: nil, createdAt: Date(), into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        XCTAssertEqual(
            try String(contentsOf: document, encoding: .utf8),
            "[example.com/article](https://example.com/article)\n"
        )
    }

    func testDrainImageProducesASiblingFileAndABareReference() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let imageData = Data([0xFF, 0xD8, 0xFF])
        let directory = try ShareInboxWriter.write(
            kind: .image, payload: imageData, payloadFileExtension: "jpg",
            urlString: nil, suggestedTitle: "A Photo", sourceApp: nil, createdAt: Date(),
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)

        let document = try publish(directory, manifest)
        let files = try FileManager.default.contentsOfDirectory(
            at: document.deletingLastPathComponent(),
            includingPropertiesForKeys: nil
        )
        let sibling = try XCTUnwrap(files.first { $0.pathExtension == "jpg" })
        XCTAssertEqual(try Data(contentsOf: sibling), imageData)
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), "![](\(sibling.lastPathComponent))\n")
        XCTAssertEqual(document.deletingPathExtension().lastPathComponent, "A Photo")
    }

    func testPendingItemsAreSortedOldestFirst() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let older = Date(timeIntervalSince1970: 1000)
        let newer = Date(timeIntervalSince1970: 2000)
        try ShareInboxWriter.write(
            kind: .text, payload: Data("newer".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: "newer", sourceApp: nil, createdAt: newer, into: root
        )
        try ShareInboxWriter.write(
            kind: .text, payload: Data("older".utf8), payloadFileExtension: nil,
            urlString: nil, suggestedTitle: "older", sourceApp: nil, createdAt: older, into: root
        )

        let pending = ShareInboxDrain.pendingItems(in: root)
        XCTAssertEqual(pending.map(\.manifest.createdAt), [older, newer])
    }
}

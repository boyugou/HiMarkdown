import XCTest
@testable import HiMarkdowniOS

/// The App Group container's Inbox path derivation, and the drain's rule that the
/// sheet's chosen filename (the manifest `suggestedTitle`) is authoritative.
///
final class ShareInboxContainerTests: XCTestCase {
    private func makeRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    func testInboxIsCreatedUnderContainer() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let inbox = ShareInboxContainer.inbox(in: root)
        XCTAssertEqual(inbox.lastPathComponent, "Inbox")
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: inbox.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
    }

    func testAppGroupIdentifierIsStable() {
        // Must match the application-groups entitlement on both targets.
        XCTAssertEqual(ShareInboxContainer.appGroupIdentifier, "group.com.himarkdown.ios")
    }

    func testInstalledAppCanAccessItsShareGroupInbox() throws {
        let inbox = try XCTUnwrap(ShareInboxContainer.inboxDirectory())
        XCTAssertEqual(inbox.lastPathComponent, "Inbox")
        XCTAssertTrue(FileManager.default.isWritableFile(atPath: inbox.path))
    }

    func testExplicitSheetNameWinsOverAnInContentHeading() throws {
        let root = try makeRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        // Text carries its own H1, but the user typed a different name in the
        // sheet (persisted as the manifest's suggestedTitle): the sheet name wins,
        // while the content still lands verbatim.
        let directory = try ShareInboxWriter.write(
            kind: .text,
            payload: Data("# In-Content Heading\n\nBody".utf8),
            payloadFileExtension: nil,
            urlString: nil,
            suggestedTitle: "My Chosen Name",
            sourceApp: nil,
            createdAt: Date(),
            into: root
        )
        let manifest = try XCTUnwrap(ShareInboxDrain.pendingItems(in: root).first?.manifest)
        let document = try ShareInboxOutput(directory: directory, root: root).write(manifest)
        XCTAssertEqual(document.lastPathComponent, "My Chosen Name.md")
        XCTAssertEqual(try String(contentsOf: document, encoding: .utf8), "# In-Content Heading\n\nBody")
    }
}

import XCTest
@testable import HiMarkdown

/// Renaming and moving on a real disk, in a temporary folder.
@MainActor
final class DocumentFileMoverTests: XCTestCase {
    private nonisolated(unsafe) var folder: URL!
    /// Every step in its order: access that starts and stops, the new place, the new permission.
    private nonisolated(unsafe) var steps: [String] = []

    override func setUpWithError() throws {
        folder = try makeMarkdownTextViewTemporaryDirectory()
        steps = []
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    private func file(_ name: String, _ text: String = "x") throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func text(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    private func move(_ url: URL, to destination: URL, granting granted: [URL] = [], taken: [URL] = []) throws {
        let mover = DocumentFileMover(
            accessURLs: { [$0] },
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { [unowned self] in steps.append("access \($0.lastPathComponent)"); return true },
                stopAccessing: { [unowned self] in steps.append("end \($0.lastPathComponent)") }
            ),
            rememberAccess: { [unowned self] in steps.append("remember \($0.lastPathComponent)") }
        )
        try mover.move(url, to: destination, granting: granted, FileRelocation(
            isTaken: { taken.contains($0) },
            finish: { [unowned self] in
                steps.append(contentsOf: $0.map { "now \($0.lastPathComponent)" })
                return []
            }
        ))
    }

    /// A new permission can only be made while there is access, and the documents
    /// have to know their new place before anything else can happen.
    func testMovingFinishesWhileThereIsAccess() throws {
        let old = try file("note.md", "hello"), target = folder.appendingPathComponent("Target")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        let new = target.appendingPathComponent("plan.md")
        try move(old, to: new, granting: [target])
        XCTAssertEqual(try text(new), "hello")
        XCTAssertFalse(exists(old))
        XCTAssertEqual(steps, [
            "access note.md", "access Target", "now plan.md", "remember plan.md", "end Target", "end note.md"
        ])
    }

    func testNoFileIsEverReplaced() throws {
        let old = try file("keep.md", "mine"), taken = try file("Target/keep.md", "other")
        XCTAssertThrowsError(try move(old, to: taken)) { error in
            guard case WorkspaceFileMutation.MutationError.destinationExists = error else { return XCTFail("\(error)") }
            XCTAssertFalse(DocumentFileMover.needsConfirmation(error), "it is not a question of permission")
        }
        XCTAssertEqual(try text(old), "mine")
        XCTAssertEqual(try text(taken), "other")
        XCTAssertEqual(steps, ["access keep.md", "end keep.md"])
    }

    func testANameThatAnOpenDocumentHasIsRefused() throws {
        let old = try file("a.md", "mine"), open = folder.appendingPathComponent("open.md")
        XCTAssertThrowsError(try move(old, to: open, taken: [open]))
        XCTAssertTrue(exists(old))
        XCTAssertFalse(exists(open))
        XCTAssertEqual(steps, [])
    }

    func testARefusalByTheSystemNeedsAConfirmation() throws {
        let old = try file("Locked/a.md"), directory = old.deletingLastPathComponent()
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        XCTAssertThrowsError(try move(old, to: directory.appendingPathComponent("b.md"))) { error in
            XCTAssertTrue(DocumentFileMover.needsConfirmation(error), "\(error)")
        }
        XCTAssertTrue(exists(old))
    }

    /// The link would lead nowhere from its new folder, and the text would be out of reach.
    func testALinkThatWouldBreakStaysWhereItIs() throws {
        _ = try file("real.md", "hello")
        _ = try file("Target/other.md")
        let link = folder.appendingPathComponent("link.md")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "real.md")
        XCTAssertThrowsError(try move(link, to: folder.appendingPathComponent("Target/link.md")))
        XCTAssertEqual(try text(link), "hello")

        let renamed = folder.appendingPathComponent("renamed.md")
        try move(link, to: renamed)
        XCTAssertEqual(try text(renamed), "hello")
    }

    func testTheNameIsSelectedWithoutItsExtension() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [], backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let field = FileNameField(name: "Field \u{1F4D2} notes.md")
        window.contentView?.addSubview(field)

        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor())
        XCTAssertEqual((editor.string as NSString).substring(with: editor.selectedRange), "Field \u{1F4D2} notes")
    }
}

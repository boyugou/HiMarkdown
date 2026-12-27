import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class WorkspaceFileMutationTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("himd-mut-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func makeFile(_ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try "x".write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testCreateFolderMakesUniqueDirectories() throws {
        let first = try WorkspaceFileMutation.createFolder(in: dir)
        XCTAssertEqual(first.lastPathComponent, "untitled folder")
        var isDir: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path, isDirectory: &isDir))
        XCTAssertTrue(isDir.boolValue)
        let second = try WorkspaceFileMutation.createFolder(in: dir)
        XCTAssertEqual(second.lastPathComponent, "untitled folder 2")
    }

    func testMoveToTrashRemovesFromOriginalLocation() throws {
        let url = try makeFile("trash-me.md")
        let place = try XCTUnwrap(WorkspaceFileMutation.moveToTrash(url, fileManager: TemporaryTrash(in: dir)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(try String(contentsOf: place, encoding: .utf8), "x")
    }

    func testDuplicateCreatesCopyWithSuffix() throws {
        let url = try makeFile("spec.md")
        let copy = try WorkspaceFileMutation.duplicate(url)
        XCTAssertEqual(copy.lastPathComponent, "spec copy.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: copy.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path), "original is preserved")
    }

    func testDuplicateTwiceNumbersTheSecondCopy() throws {
        let url = try makeFile("spec.md")
        _ = try WorkspaceFileMutation.duplicate(url)
        let second = try WorkspaceFileMutation.duplicate(url)
        XCTAssertEqual(second.lastPathComponent, "spec copy 2.md")
    }

    func testDuplicateContentMatchesOriginal() throws {
        let url = dir.appendingPathComponent("note.md")
        try "hello world".write(to: url, atomically: true, encoding: .utf8)
        let copy = try WorkspaceFileMutation.duplicate(url)
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "hello world")
    }

    func testRenameKeepsExtensionWhenNoneGiven() throws {
        let url = try makeFile("old.md")
        let renamed = try WorkspaceFileMutation.rename(url, to: "new")
        XCTAssertEqual(renamed.lastPathComponent, "new.md")
        XCTAssertTrue(FileManager.default.fileExists(atPath: renamed.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testRenameHonorsExplicitExtension() throws {
        let url = try makeFile("old.md")
        let renamed = try WorkspaceFileMutation.rename(url, to: "new.markdown")
        XCTAssertEqual(renamed.lastPathComponent, "new.markdown")
    }

    func testAFolderGetsExactlyTheNameThatWasTyped() throws {
        for (old, new) in [("Notes", "Work"), ("v2.1", "Final"), ("Drafts", "v2.2")] {
            let folder = dir.appendingPathComponent(old)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            XCTAssertEqual(try WorkspaceFileMutation.rename(folder, to: new).lastPathComponent, new)
        }
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: dir.path).sorted(),
            ["Final", "Work", "v2.2"]
        )
    }

    func testANameWithAPeriodStaysADocument() throws {
        let url = try makeFile("plan.md")
        XCTAssertEqual(try WorkspaceFileMutation.rename(url, to: "Plan 2.1").lastPathComponent, "Plan 2.1.md")
    }

    /// The tab has the only copy of its text once its file is gone. Another file with that name would
    /// be loaded into it as a change from outside.
    func testTheNameOfAnOpenDocumentIsTakenAfterItsFileIsGone() throws {
        let plan = try makeFile("plan.md"), other = try makeFile("other.md")
        let folder = dir.appendingPathComponent("Old"), inside = folder.appendingPathComponent("a.md")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try "x".write(to: inside, atomically: true, encoding: .utf8)
        var workspace = MarkdownDocumentWorkspace()
        workspace.addOrActivate(try MarkdownFileService().load(plan))
        workspace.addOrActivate(try MarkdownFileService().load(inside))
        try FileManager.default.removeItem(at: plan)
        try FileManager.default.removeItem(at: folder)
        let newFolder = dir.appendingPathComponent("New")
        try FileManager.default.createDirectory(at: newFolder, withIntermediateDirectories: false)

        for (url, name) in [(other, "plan"), (newFolder, "Old")] {
            XCTAssertThrowsError(try WorkspaceFileMutation.rename(url, to: name) {
                workspace.hasOpenDocument(at: $0, besides: [url])
            })
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        }
        // The open document itself may change the case of its name.
        workspace.addOrActivate(try MarkdownFileService().load(other))
        XCTAssertEqual(try WorkspaceFileMutation.rename(other, to: "Other") {
            workspace.hasOpenDocument(at: $0, besides: [other])
        }.lastPathComponent, "Other.md")
    }

    func testRenameToSameNameIsNoOp() throws {
        let url = try makeFile("same.md")
        let result = try WorkspaceFileMutation.rename(url, to: "same.md")
        XCTAssertEqual(result.standardizedFileURL, url.standardizedFileURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testRenameRejectsEmptyName() throws {
        let url = try makeFile("x.md")
        XCTAssertThrowsError(try WorkspaceFileMutation.rename(url, to: "   "))
    }

    func testRenameRejectsNameWithSeparator() throws {
        let url = try makeFile("x.md")
        XCTAssertThrowsError(try WorkspaceFileMutation.rename(url, to: "a/b"))
    }

    func testRenameRejectsExistingDestination() throws {
        let url = try makeFile("a.md")
        _ = try makeFile("b.md")
        XCTAssertThrowsError(try WorkspaceFileMutation.rename(url, to: "b.md")) { error in
            guard case WorkspaceFileMutation.MutationError.destinationExists = error else {
                return XCTFail("expected destinationExists, got \(error)")
            }
        }
    }

    private var volumeIsCaseInsensitive: Bool {
        let probe = dir.appendingPathComponent("CaseProbe.md")
        try? "x".write(to: probe, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: probe) }
        return FileManager.default.fileExists(atPath: dir.appendingPathComponent("caseprobe.md").path)
    }

    func testCaseOnlyRenameSucceedsOnACaseInsensitiveVolume() throws {
        try XCTSkipUnless(volumeIsCaseInsensitive, "needs a case-insensitive volume")
        let url = dir.appendingPathComponent("notes.md")
        try "keep me".write(to: url, atomically: true, encoding: .utf8)

        let renamed = try WorkspaceFileMutation.rename(url, to: "Notes")

        XCTAssertEqual(renamed.lastPathComponent, "Notes.md")
        let names = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(names, ["Notes.md"], "the file carries the new case and no temporary name is left behind")
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "keep me")
    }

    /// The sandbox lets the app rename a single file that was opened, but give it no other name first.
    func testOtherCapitalsNeedNoTemporaryName() throws {
        let url = try makeFile("notes.md")
        try XCTSkipUnless(url.isOnVolumeIgnoringCase)
        let renamed = try WorkspaceFileMutation.rename(url, to: "Notes.md", fileManager: RefusingMoves())
        XCTAssertEqual(renamed.lastPathComponent, "Notes.md")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path), ["Notes.md"])
    }

    /// Two entries for one file are no other spelling of each other, also when their names are.
    func testASecondLinkToTheFileIsNotReplaced() throws {
        let url = try makeFile("notes.md")
        let folder = dir.appendingPathComponent("Folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        for link in [dir.appendingPathComponent("other.md"), folder.appendingPathComponent("Notes.md")] {
            try FileManager.default.linkItem(at: url, to: link)
            XCTAssertThrowsError(try WorkspaceFileMutation.move(url, to: link))
            XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
            XCTAssertTrue(FileManager.default.fileExists(atPath: link.path))
        }
    }

    func testRenameStillRejectsADifferentFileThatDiffersOnlyByCase() throws {
        try XCTSkipUnless(volumeIsCaseInsensitive, "needs a case-insensitive volume")
        let first = try makeFile("a.md")
        // On a case-insensitive volume "A.md" is "a.md", so a second file cannot exist beside it:
        // renaming another file to "A.md" collides with the first.
        let other = try makeFile("b.md")
        XCTAssertThrowsError(try WorkspaceFileMutation.rename(other, to: "A.md")) { error in
            guard case WorkspaceFileMutation.MutationError.destinationExists = error else {
                return XCTFail("expected destinationExists, got \(error)")
            }
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
    }
}

private final class RefusingMoves: FileManager, @unchecked Sendable {
    override func moveItem(at source: URL, to destination: URL) throws { throw CocoaError(.fileWriteNoPermission) }
}

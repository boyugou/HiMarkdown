import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Covers the off-main external-change probe used by the scene-active scan.
/// The probe reproduces `MarkdownFileService`'s byte-read + decode + compare
/// verbatim; these tests pin that the relocation off the main actor preserves
/// the exact detection semantics (including the mtime-preserving-change
/// guarantee) and that the check is genuinely executable off the main actor.
/// Reads the current thread in a synchronous context so it can be sampled from
/// inside a detached task (`Thread.isMainThread` is unavailable from an async
/// context directly). Global and synchronous, so it is `Sendable`-callable.
private func executingOnMainThread() -> Bool {
    Thread.isMainThread
}

final class ExternalChangeProbeTests: XCTestCase {
    func testProbeReportsUnchangedForUntouchedFile() throws {
        let url = try writeFile("# Original\n", named: "Untouched.md")
        let target = try loadedTarget(at: url)

        XCTAssertEqual(ExternalChangeProbe.run(target), .unchanged)
    }

    func testProbeReportsChangeWithWarningWhenContentDiffers() throws {
        let url = try writeFile("# Original\n", named: "Changed.md")
        let target = try loadedTarget(at: url)

        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)

        guard case .changed(let warning, let reload) = ExternalChangeProbe.run(target) else {
            return XCTFail("Expected a content change to be detected")
        }
        XCTAssertEqual(warning.url, url)
        XCTAssertTrue(warning.fingerprint.exists)
        XCTAssertEqual(try XCTUnwrap(reload).text, "# Changed elsewhere\n")
    }

    /// The defended guarantee mirrored from
    /// `MarkdownFileServiceTests.testSaveFailsWhenFileContentChangedButModificationDateDidNotIncrease`:
    /// a tool that rewrites the file's content while preserving its modification
    /// date must still be caught, because the check compares the decoded bytes,
    /// not the timestamp. Relocating the check off the main actor must not
    /// weaken this.
    func testProbeDetectsContentChangeWhenModificationDateForcedBack() throws {
        let url = try writeFile("# Original\n", named: "TimestampConflict.md")
        let service = MarkdownFileService()
        let document = try service.load(url)
        let loadedModificationDate = try XCTUnwrap(document.loadedFileModificationDate)
        let target = ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: document
        )

        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: loadedModificationDate], ofItemAtPath: url.path)

        guard case .changed = ExternalChangeProbe.run(target) else {
            return XCTFail("A mtime-preserving content change must still be detected")
        }
    }

    func testProbeReportsDeletionAsChangeWithMissingFingerprint() throws {
        let url = try writeFile("# Original\n", named: "Deleted.md")
        let target = try loadedTarget(at: url)

        try FileManager.default.removeItem(at: url)

        XCTAssertEqual(
            ExternalChangeProbe.run(target),
            .changed(warning: ExternalChangeWarning(url: url, fingerprint: .missing), reload: nil)
        )
    }

    func testWorkspaceRenameUsesIdentityWhenTheBookmarkStillPointsToTheOldPath() throws {
        let before = try writeFile("# Original\n", named: "Before.md")
        let workspace = before.deletingLastPathComponent()
        let after = workspace.appendingPathComponent("After.md")
        let copy = workspace.appendingPathComponent("Copy.md")
        let target = try loadedTarget(at: before, workspaceAccessURL: workspace)
        XCTAssertNotNil(target.documentToCheck.diskIdentity)
        try FileManager.default.copyItem(at: before, to: copy)
        try FileManager.default.moveItem(at: before, to: after)

        guard case .relocated(let relocation) = ExternalChangeProbe.run(target) else {
            return XCTFail("A unique, authorized match should be attached to the open session.")
        }
        XCTAssertEqual(relocation.url.canonicalDocumentPath, after.canonicalDocumentPath)
        XCTAssertNil(relocation.warning)
        var tabs = MarkdownDocumentWorkspace(initial: target.documentToCheck)
        tabs.activeDocument.text += "Edited in the existing tab.\n"
        XCTAssertEqual(
            tabs.applyExternalFileChange(
                .relocated(relocation),
                checked: target.documentToCheck,
                protectingActiveEditor: false
            ),
            .relocated(bookmark: relocation.bookmark, warning: nil)
        )
        XCTAssertEqual(tabs.activeDocumentID, target.sessionID)
        var edited = tabs.activeDocument
        try MarkdownFileService().save(&edited, to: relocation.url)
        XCTAssertEqual(try String(contentsOf: after, encoding: .utf8), edited.text)
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "# Original\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: before.path))
    }

    func testRenameDoesNotGuessAmongHardLinksOrSearchWithoutWorkspaceAccess() throws {
        let before = try writeFile("# Original\n", named: "Before.md")
        let folder = before.deletingLastPathComponent()
        let after = folder.appendingPathComponent("After.md")
        let secondLink = folder.appendingPathComponent("Another.md")
        let authorized = try loadedTarget(at: before, workspaceAccessURL: folder)
        let standalone = try loadedTarget(at: before)
        try FileManager.default.moveItem(at: before, to: after)
        let missing = ExternalChangeProbeOutcome.changed(
            warning: ExternalChangeWarning(url: before, fingerprint: .missing), reload: nil
        )
        XCTAssertEqual(ExternalChangeProbe.run(standalone), missing)

        try FileManager.default.linkItem(at: after, to: secondLink)
        XCTAssertEqual(ExternalChangeProbe.run(authorized), missing)
    }

    func testRemovingOneNameDoesNotRetargetToItsSurvivingHardLink() throws {
        let before = try writeFile("Same inode\n", named: "Original.md")
        let folder = before.deletingLastPathComponent()
        let otherName = folder.appendingPathComponent("Existing.md")
        try FileManager.default.linkItem(at: before, to: otherName)
        let target = try loadedTarget(at: before, workspaceAccessURL: folder)
        XCTAssertEqual(target.documentToCheck.diskIdentity?.linkCount, 2)
        try FileManager.default.removeItem(at: before)

        XCTAssertEqual(
            ExternalChangeProbe.run(target),
            .changed(warning: ExternalChangeWarning(url: before, fingerprint: .missing), reload: nil)
        )
    }

    func testCoordinatedReadChecksRequiredIdentityEvenBeforeFirstSaveBaseline() throws {
        let original = try writeFile("Draft contents\n", named: "Backing.md")
        let copy = original.deletingLastPathComponent().appendingPathComponent("Different.md")
        try FileManager.default.copyItem(at: original, to: copy)
        var draft = try MarkdownFileService().load(original)
        let identity = try XCTUnwrap(draft.diskIdentity)
        draft.loadedFileModificationDate = nil
        draft.fileURL = copy
        guard case .changed(let fingerprint, nil) = try MarkdownFileService()
            .observeExternalDisk(for: draft, requiring: identity) else {
            return XCTFail("The other file must not be recognized as the draft's backing file.")
        }
        XCTAssertEqual(fingerprint, .missing)
    }

    func testIdenticalAtomicReplacementRebindsTheDiskIdentityBeforeALaterRename() throws {
        let url = try writeFile("Same contents\n", named: "Original.md")
        let folder = url.deletingLastPathComponent()
        let initial = try loadedTarget(at: url, workspaceAccessURL: folder)
        var tabs = MarkdownDocumentWorkspace(initial: initial.documentToCheck)
        try "Same contents\n".write(to: url, atomically: true, encoding: .utf8)

        let outcome = ExternalChangeProbe.run(initial)
        guard case .updatedIdentity(let identity?) = outcome else {
            return XCTFail("The unchanged contents now belong to a new disk identity.")
        }
        XCTAssertNotEqual(identity, initial.documentToCheck.diskIdentity)
        XCTAssertEqual(tabs.applyExternalFileChange(
            outcome,
            checked: initial.documentToCheck,
            protectingActiveEditor: false
        ), .unchanged)
        let moved = folder.appendingPathComponent("After.md")
        try FileManager.default.moveItem(at: url, to: moved)
        let updated = ResolvedExternalChangeTarget(
            sessionID: tabs.activeDocumentID,
            originalURL: url,
            documentToCheck: tabs.activeDocument,
            workspaceAccessURL: folder
        )
        guard case .relocated(let relocation) = ExternalChangeProbe.run(updated) else {
            return XCTFail("A later rename must match the atomically replaced file.")
        }
        XCTAssertEqual(relocation.url.canonicalDocumentPath, moved.canonicalDocumentPath)
    }

    func testMovedBookmarkOutsideTheOriginalFolderDoesNotReplaceTheTab() throws {
        let resolvedURL = try writeFile("# Original\n", named: "Resolved.md")
        let originalURL = resolvedURL.deletingLastPathComponent().appendingPathComponent("Other folder/Requested.md")
        let document = try MarkdownFileService().load(resolvedURL)
        let target = ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: originalURL,
            documentToCheck: document
        )

        XCTAssertEqual(
            ExternalChangeProbe.run(target),
            .changed(warning: ExternalChangeWarning(url: originalURL, fingerprint: .missing), reload: nil)
        )
    }

    /// Structural proof that the check runs off the main actor: `run` is
    /// `nonisolated` and captures no non-`Sendable` state, so it executes inside
    /// a detached task on the cooperative pool (never the main thread). The
    /// scene-active scan awaits exactly such a detached task, so the main actor
    /// is suspended — not blocked — for the duration of the disk reads.
    func testProbeRunsOffTheMainActor() async throws {
        let url = try writeFile("# Original\n", named: "OffMain.md")
        let target = try loadedTarget(at: url)

        let (outcome, ranOffMainThread) = await Task.detached(priority: .userInitiated) {
            (ExternalChangeProbe.run(target), !executingOnMainThread())
        }.value

        XCTAssertTrue(ranOffMainThread, "the probe must execute off the main thread")
        XCTAssertEqual(outcome, .unchanged)
    }

    private func loadedTarget(at url: URL, workspaceAccessURL: URL? = nil) throws -> ResolvedExternalChangeTarget {
        let document = try MarkdownFileService().load(url)
        return ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: document,
            workspaceAccessURL: workspaceAccessURL
        )
    }

    private func writeFile(_ contents: String, named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

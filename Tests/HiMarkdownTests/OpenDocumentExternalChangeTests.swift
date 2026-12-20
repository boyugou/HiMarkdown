import XCTest
@testable import HiMarkdown

final class OpenDocumentExternalChangeTests: XCTestCase {
    func testAtomicAndInPlaceWritesReloadTheSameOpenTab() throws {
        for atomic in [true, false] {
            let original = try openFile()
            var workspace = MarkdownDocumentWorkspace(initial: original)
            let other = MarkdownDocument.empty
            workspace.addNew(other)
            let url = try XCTUnwrap(original.fileURL)
            try "External version\r\n".write(to: url, atomically: atomic, encoding: .utf8)

            XCTAssertEqual(workspace.applyExternalFileChange(
                try probe(original),
                checked: original,
                protectingActiveEditor: false
            ), .reloaded)

            XCTAssertEqual(workspace.activeDocumentID, other.sessionID)
            workspace.setActive(id: original.sessionID)
            XCTAssertEqual(workspace.activeDocument.fileURL, original.fileURL)
            XCTAssertEqual(workspace.activeDocument.text, "External version\r\n")
            XCTAssertEqual(workspace.activeDocument.text, workspace.activeDocument.savedText)
            XCTAssertEqual(workspace.activeDocument.lineEnding, .crlf)
            XCTAssertEqual(workspace.documents.count, 2)
        }
    }

    func testLocalEditsAndInFlightEditorDraftsArePreserved() throws {
        let original = try openFile()
        let url = try XCTUnwrap(original.fileURL)
        try "External version\n".write(to: url, atomically: true, encoding: .utf8)
        let observed = try probe(original)

        for pendingDraft in [true, false] {
            var local = original
            if !pendingDraft { local.text = "Local version\n" }
            var workspace = MarkdownDocumentWorkspace(initial: local)

            guard case .warning = workspace.applyExternalFileChange(
                observed,
                checked: original,
                protectingActiveEditor: pendingDraft
            ) else {
                return XCTFail("An edit or editor draft needs the inline recovery warning")
            }
            XCTAssertEqual(workspace.activeDocument, local)
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "External version\n")
        }
    }

    func testProbeCannotReplaceATabWithANewerSavedBaseline() throws {
        let original = try openFile()
        let url = try XCTUnwrap(original.fileURL)
        try "External version\n".write(to: url, atomically: true, encoding: .utf8)
        let observed = try probe(original)
        try "Newly loaded version\n".write(to: url, atomically: true, encoding: .utf8)
        let current = original.refreshed(fromDisk: try MarkdownFileService().load(url))
        var workspace = MarkdownDocumentWorkspace(initial: current)

        XCTAssertEqual(workspace.applyExternalFileChange(
            observed,
            checked: original,
            protectingActiveEditor: false
        ), .discarded)
        XCTAssertEqual(workspace.activeDocument, current)
    }

    func testDeletionLeavesTheBufferAvailableForRecovery() throws {
        let original = try openFile()
        let url = try XCTUnwrap(original.fileURL)
        var workspace = MarkdownDocumentWorkspace(initial: original)
        try FileManager.default.removeItem(at: url)

        XCTAssertEqual(
            workspace.applyExternalFileChange(
                try probe(original),
                checked: original,
                protectingActiveEditor: false
            ),
            .warning(ExternalChangeWarning(url: url, fingerprint: .missing))
        )
        XCTAssertEqual(workspace.activeDocument, original)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testRenameCannotTurnAnAutosaveIntoAnUnprotectedWrite() throws {
        var original = try openFile()
        let before = try XCTUnwrap(original.fileURL)
        let after = before.deletingLastPathComponent().appendingPathComponent("Renamed.md")
        try FileManager.default.moveItem(at: before, to: after)
        try "Also edited externally\n".write(to: after, atomically: true, encoding: .utf8)
        original.text = "Local draft\n"
        let files = MarkdownFileService()
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(),
            resolveBookmark: { _ in ResolvedSecurityScopedBookmark(url: after, isStale: true) },
            forgetBookmark: { _ in }
        )
        let autosave = BackgroundAutoSaveWriter(
            saveAccess: access,
            saveFile: files.save,
            untitledAutosaveURL: { _ in nil }
        )

        let result = autosave.autoSave(original)
        XCTAssertNil(result.document)
        XCTAssertNil(result.alert)
        XCTAssertEqual(result.externalChange, ExternalChangeWarning(url: before, fingerprint: .missing))
        XCTAssertFalse(FileManager.default.fileExists(atPath: before.path))
        XCTAssertEqual(try String(contentsOf: after, encoding: .utf8), "Also edited externally\n")
    }

    func testRenamedTabKeepsItsIdentityAndSavesToTheVerifiedLocation() throws {
        let original = try openFile()
        let relocation = try renameAndProbe(original)
        var workspace = MarkdownDocumentWorkspace(initial: original)
        workspace.activeDocument.text = "Local draft\n"

        XCTAssertEqual(
            workspace.applyExternalFileChange(
                .relocated(relocation),
                checked: original,
                protectingActiveEditor: false
            ),
            .relocated(bookmark: relocation.bookmark, warning: nil)
        )
        XCTAssertEqual(workspace.activeDocumentID, original.sessionID)
        XCTAssertEqual(workspace.activeDocument.displayName, "Renamed.md")
        XCTAssertTrue(workspace.activeDocument.isDirty)

        var saved = workspace.activeDocument
        let access = SecurityScopedSaveAccess(
            fileAccess: SecurityScopedFileAccess(), resolveBookmark: { _ in
                var stale = false
                let resolved = try URL(
                    resolvingBookmarkData: relocation.bookmark,
                    options: [.withSecurityScope, .withoutUI],
                    relativeTo: nil,
                    bookmarkDataIsStale: &stale
                )
                return ResolvedSecurityScopedBookmark(url: resolved, isStale: stale)
            }, forgetBookmark: { _ in }
        )
        try access.writeDocument(&saved, to: relocation.url, save: MarkdownFileService().save)
        XCTAssertEqual(try String(contentsOf: relocation.url, encoding: .utf8), "Local draft\n")
        XCTAssertFalse(FileManager.default.fileExists(atPath: try XCTUnwrap(original.fileURL).path))
    }

    func testRenameWithAnExternalEditKeepsTheDirtyDraftAndShowsRecoveryAtTheNewPath() throws {
        let original = try openFile()
        let relocation = try renameAndProbe(original, editingTo: "External version\n")
        var workspace = MarkdownDocumentWorkspace(initial: original)
        workspace.activeDocument.text = "Local draft\n"
        let warning = try XCTUnwrap(relocation.warning)

        XCTAssertEqual(
            workspace.applyExternalFileChange(
                .relocated(relocation),
                checked: original,
                protectingActiveEditor: false
            ),
            .relocated(bookmark: relocation.bookmark, warning: warning)
        )
        XCTAssertEqual(warning.url, relocation.url)
        XCTAssertEqual(workspace.activeDocument.fileURL, relocation.url)
        XCTAssertEqual(workspace.activeDocument.text, "Local draft\n")
        XCTAssertEqual(try String(contentsOf: relocation.url, encoding: .utf8), "External version\n")
    }

    private func renameAndProbe(
        _ original: MarkdownDocument,
        editingTo text: String? = nil
    ) throws -> ExternalFileRelocation {
        let before = try XCTUnwrap(original.fileURL)
        let bookmark = try before.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let after = before.deletingLastPathComponent().appendingPathComponent("Renamed.md")
        try FileManager.default.moveItem(at: before, to: after)
        if let text { try text.write(to: after, atomically: false, encoding: .utf8) }
        var stale = false
        let resolved = try URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        )
        var checking = original
        checking.fileURL = resolved
        let target = ResolvedExternalChangeTarget(
            sessionID: original.sessionID,
            originalURL: before,
            documentToCheck: checking
        )
        guard case .relocated(let relocation) = ExternalChangeProbe.run(target)
        else { throw WatchTestError.renameNotRecognized }
        XCTAssertEqual(relocation.url.resolvingSymlinksInPath(), after.resolvingSymlinksInPath())
        return relocation
    }

    func testStandaloneWatchSeesAtomicReplacementAndSubsequentInPlaceWrite() async throws {
        let original = try openFile()
        let url = try XCTUnwrap(original.fileURL)

        try await expectWatcherEvent(.invalidated, at: url) {
            try "Atomic replacement\n".write(to: url, atomically: true, encoding: .utf8)
        }

        let reopened = original.refreshed(fromDisk: try MarkdownFileService().load(url))
        try await expectWatcherEvent(.changed, at: url) {
            try "In-place change\n".write(to: url, atomically: false, encoding: .utf8)
        }

        var workspace = MarkdownDocumentWorkspace(initial: reopened)
        let disk = try probe(reopened)
        XCTAssertEqual(
            workspace.applyExternalFileChange(disk, checked: reopened, protectingActiveEditor: false),
            .reloaded
        )
        XCTAssertEqual(workspace.activeDocument.text, "In-place change\n")
    }

    private func expectWatcherEvent(
        _ expected: OpenDocumentFileWatch.Event, at url: URL, write: @escaping @Sendable () throws -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            group.addTask {
                var events = OpenDocumentFileWatch.events(at: url).makeAsyncIterator()
                guard await events.next() == .ready else { throw WatchTestError.streamEnded }
                try write()
                while let event = await events.next() {
                    if event == expected { return }
                }
                throw WatchTestError.streamEnded
            }
            group.addTask {
                try await Task.sleep(for: .seconds(5))
                throw WatchTestError.timedOut
            }
            defer { group.cancelAll() }
            try await group.next()
        }
    }

    private enum WatchTestError: Error {
        case streamEnded
        case timedOut
        case renameNotRecognized
    }

    private func openFile() throws -> MarkdownDocument {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Note.md")
        try "Original\n".write(to: url, atomically: true, encoding: .utf8)
        return try MarkdownFileService().load(url)
    }

    private func probe(_ document: MarkdownDocument) throws -> ExternalChangeProbeOutcome {
        ExternalChangeProbe.run(ResolvedExternalChangeTarget(
            sessionID: document.sessionID, originalURL: try XCTUnwrap(document.fileURL), documentToCheck: document
        ))
    }
}

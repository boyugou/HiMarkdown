import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class DocumentAccessServiceTests: XCTestCase {
    func testLoadUsesResolvedBookmarkURLWhenBookmarkExists() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { url in
            XCTAssertEqual(url, requestedURL)
            return ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: false)
        }

        let document = try service.load(requestedURL)

        XCTAssertEqual(document.fileURL, resolvedURL)
        XCTAssertEqual(recorder.loadedURLs, [resolvedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [resolvedURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [resolvedURL])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(resolvedURL), .stop(resolvedURL)])
    }

    func testLoadAtPathIgnoresBookmarkForFileMovedElsewhere() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Notes/Note.md")
        let movedURL = URL(fileURLWithPath: "/tmp/Archive/Note.md")
        let recorder = DocumentAccessRecorder()
        let access = SecurityScopedFileAccess(
            startAccessing: recorder.startSecurityScopedAccess, stopAccessing: recorder.stopSecurityScopedAccess
        )
        let bookmarks = SecurityScopedSaveAccess(fileAccess: access, resolveBookmark: { url in
            XCTAssertEqual(url, requestedURL)
            return ResolvedSecurityScopedBookmark(url: movedURL, isStale: false)
        }, forgetBookmark: recorder.forgetBookmark)
        let loader = DocumentFileLoader(
            fileAccess: access, bookmarkAccess: bookmarks, loadFile: recorder.load,
            rememberBookmark: recorder.rememberBookmark
        )

        let document = try loader.load(
            requestedURL, requiresRequestedPath: true, didOpen: recorder.rememberRecentDocument
        )

        XCTAssertEqual(document.fileURL, requestedURL)
        XCTAssertEqual(recorder.loadedURLs, [requestedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [requestedURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [requestedURL])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(requestedURL), .stop(requestedURL)])
    }

    func testLoadFallsBackToRequestedURLWhenBookmarkIsMissing() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { _ in
            throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing
        }

        let document = try service.load(requestedURL)

        XCTAssertEqual(document.fileURL, requestedURL)
        XCTAssertEqual(recorder.loadedURLs, [requestedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [requestedURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [requestedURL])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(requestedURL), .stop(requestedURL)])
    }

    func testLoadRefreshesStaleResolvedBookmarkAfterSuccessfulLoad() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { _ in
            ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: true)
        }

        _ = try service.load(requestedURL)

        XCTAssertEqual(recorder.loadedURLs, [resolvedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [resolvedURL, resolvedURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [resolvedURL])
    }

    func testLoadFallsBackToDirectAccessWhenBookmarkResolutionFails() throws {
        // A corrupt or incompatible stored bookmark (e.g. NSFileReadCorruptFileError,
        // "isn't in the correct format") must not block opening a file the user
        // explicitly selected: drop the bad bookmark and open the URL directly.
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { _ in
            throw CocoaError(.fileReadCorruptFile)
        }

        let document = try service.load(requestedURL)

        XCTAssertEqual(document.fileURL, requestedURL)
        XCTAssertEqual(recorder.loadedURLs, [requestedURL])
        XCTAssertEqual(recorder.forgottenBookmarkURLs, [requestedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [requestedURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [requestedURL])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(requestedURL), .stop(requestedURL)])
    }

    func testSaveDelegatesWriteAndRemembersSuccessfulAccess() throws {
        let saveURL = URL(fileURLWithPath: "/tmp/Saved.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder)
        var document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        try service.save(&document, to: saveURL)

        XCTAssertEqual(document.fileURL, saveURL)
        XCTAssertEqual(recorder.savedURLs, [saveURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [saveURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [saveURL])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(saveURL), .stop(saveURL)])
    }

    func testSaveRemembersActualDocumentURLAfterSuccessfulWrite() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let writtenURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        let recorder = DocumentAccessRecorder()
        recorder.savedDocumentURL = writtenURL
        let service = makeService(recorder: recorder)
        var document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        try service.save(&document, to: requestedURL)

        XCTAssertEqual(recorder.savedURLs, [requestedURL])
        XCTAssertEqual(document.fileURL, writtenURL)
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [writtenURL])
        XCTAssertEqual(recorder.recentDocumentURLs, [writtenURL])
    }

    func testSaveAsUsesPanelDestinationWithMovedSourceAndOptionalBookmark() throws {
        let original = URL(fileURLWithPath: "/tmp/Original/Note.md")
        let moved = URL(fileURLWithPath: "/tmp/Moved/Note.md")
        let selected = URL(fileURLWithPath: "/tmp/Selected/Note.md")
        let recorder = DocumentAccessRecorder()
        recorder.bookmarkError = CocoaError(.fileWriteNoPermission)
        let service = makeService(recorder: recorder) { url in
            XCTAssertEqual(url, original, "Only resolve the source's bookmark")
            return ResolvedSecurityScopedBookmark(url: moved, isStale: false)
        }
        var document = MarkdownDocument(
            displayName: "Note.md",
            text: "# New",
            fileURL: original,
            savedText: "# Old",
            loadedFileModificationDate: Date()
        )

        try service.saveAs(&document, to: selected)

        XCTAssertEqual(document.fileURL, selected)
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(recorder.savedURLs, [selected])
        XCTAssertEqual(recorder.sourceURLsBeforeSave, [moved])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [selected])
        XCTAssertEqual(recorder.recentDocumentURLs, [selected])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(selected), .stop(selected)])
    }

    func testSaveUsesResolvedBookmarkForAnEquivalentPath() throws {
        // A bookmark-only file (e.g. restored after relaunch) is only writable
        // in the sandbox through its bookmark-resolved URL — save must hold the
        // scope on, and write through, that URL, like load does.
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let resolvedURL = URL(fileURLWithPath: "/private/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { url in
            XCTAssertEqual(url, requestedURL)
            return ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: false)
        }
        var document = MarkdownDocument(
            displayName: "Draft.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        try service.save(&document, to: requestedURL)

        XCTAssertEqual(recorder.savedURLs, [resolvedURL])
        XCTAssertEqual(document.fileURL, resolvedURL)
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(resolvedURL), .stop(resolvedURL)])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [resolvedURL])
    }

    func testSaveAsDoesNotFollowAnOldBookmarkToADifferentDestination() throws {
        let requested = URL(fileURLWithPath: "/tmp/Requested.md")
        let formerFile = URL(fileURLWithPath: "/tmp/Former file.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder) { _ in
            ResolvedSecurityScopedBookmark(url: formerFile, isStale: true)
        }
        var document = MarkdownDocument.empty
        document.text = "Local draft"

        XCTAssertThrowsError(try service.save(&document, to: requested)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalDeletionDetected)
        }
        XCTAssertEqual(recorder.savedURLs, [])
        XCTAssertNil(document.fileURL)
    }

    func testAutoSaveDelegatesWriteWithoutRecordingRecentDocumentsOrBookmarks() throws {
        let autosaveURL = URL(fileURLWithPath: "/tmp/HiMarkdownAutosave/Untitled.md")
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder)
        var document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Draft\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )

        try service.autoSave(&document, to: autosaveURL)

        XCTAssertEqual(document.fileURL, autosaveURL)
        XCTAssertEqual(recorder.savedURLs, [autosaveURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [])
        XCTAssertEqual(recorder.recentDocumentURLs, [])
        // Autosave must hold security-scoped access around the write, like
        // save: a sandboxed write to a file outside the container fails
        // otherwise.
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(autosaveURL), .stop(autosaveURL)])
    }

    func testExternalChangeCheckUsesResolvedBookmarkURLWhenAvailable() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        let recorder = DocumentAccessRecorder()
        recorder.externalChangeResults[resolvedURL] = true
        let service = makeService(recorder: recorder) { _ in
            ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: false)
        }
        let document = MarkdownDocument(
            displayName: "Requested.md",
            text: "# Local\n",
            fileURL: requestedURL,
            savedText: "# Local\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 0)
        )

        XCTAssertTrue(try service.hasExternalChanges(for: document))
        XCTAssertEqual(recorder.externalChangeCheckDocuments.map(\.fileURL), [resolvedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [])
        XCTAssertEqual(recorder.recentDocumentURLs, [])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(resolvedURL), .stop(resolvedURL)])
    }

    func testExternalChangeCheckFallsBackToDocumentURLWhenBookmarkIsMissing() throws {
        let url = URL(fileURLWithPath: "/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        recorder.externalChangeResults[url] = true
        let service = makeService(recorder: recorder)
        let document = MarkdownDocument(
            displayName: "Requested.md",
            text: "# Local\n",
            fileURL: url,
            savedText: "# Local\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 0)
        )

        XCTAssertTrue(try service.hasExternalChanges(for: document))
        XCTAssertEqual(recorder.externalChangeCheckDocuments.map(\.fileURL), [url])
    }

    func testExternalChangeWarningUsesResolvedBookmarkURLForFingerprintButKeepsDocumentURLInWarning() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let resolvedURL = URL(fileURLWithPath: "/tmp/Resolved.md")
        let fingerprint = ExternalFileFingerprint(
            exists: true,
            modificationDate: Date(timeIntervalSince1970: 5),
            fileSize: 100
        )
        let recorder = DocumentAccessRecorder()
        recorder.externalFingerprints[resolvedURL] = fingerprint
        let service = makeService(recorder: recorder) { _ in
            ResolvedSecurityScopedBookmark(url: resolvedURL, isStale: false)
        }
        let document = MarkdownDocument(
            displayName: "Requested.md",
            text: "# Local\n",
            fileURL: requestedURL,
            savedText: "# Local\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 0)
        )

        let warning = try service.externalChangeWarning(for: document)

        XCTAssertEqual(warning, ExternalChangeWarning(url: requestedURL, fingerprint: fingerprint))
        XCTAssertEqual(recorder.externalFingerprintDocuments.map(\.fileURL), [resolvedURL])
        XCTAssertEqual(recorder.rememberedBookmarkURLs, [])
        XCTAssertEqual(recorder.recentDocumentURLs, [])
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(resolvedURL), .stop(resolvedURL)])
    }

    func testSecurityScopedAccessStopsAfterLoadFailure() {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        recorder.loadError = CocoaError(.fileReadNoSuchFile)
        let service = makeService(recorder: recorder)

        XCTAssertThrowsError(try service.load(requestedURL))
        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(requestedURL), .stop(requestedURL)])
    }

    func testSecurityScopedAccessDoesNotStopWhenStartReturnsFalse() throws {
        let requestedURL = URL(fileURLWithPath: "/tmp/Requested.md")
        let recorder = DocumentAccessRecorder()
        recorder.shouldStartSecurityScopedAccess = false
        let service = makeService(recorder: recorder)

        _ = try service.load(requestedURL)

        XCTAssertEqual(recorder.securityScopedAccessEvents, [.start(requestedURL)])
    }

    func testExternalChangeCheckReturnsFalseForUnsavedDocument() throws {
        let recorder = DocumentAccessRecorder()
        let service = makeService(recorder: recorder)
        let document = MarkdownDocument(
            displayName: "Untitled.md",
            text: "# Local\n",
            fileURL: nil,
            savedText: "# Local\n",
            loadedFileModificationDate: nil
        )

        XCTAssertFalse(try service.hasExternalChanges(for: document))
        XCTAssertEqual(recorder.externalChangeCheckDocuments.map(\.fileURL), [])
        XCTAssertNil(try service.externalChangeWarning(for: document))
        XCTAssertEqual(recorder.externalFingerprintDocuments.map(\.fileURL), [])
    }

    func testExternalScanKeepsTheMainThreadFreeWhileResolvingTheBookmark() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Note.md")
        try "Original text".write(to: url, atomically: true, encoding: .utf8)
        let document = try MarkdownFileService().load(url)
        let enteredResolver = expectation(description: "The external scan reached the bookmark resolver")
        let releaseResolver = DispatchSemaphore(value: 0)
        let service = makeService(recorder: DocumentAccessRecorder()) { requestedURL in
            XCTAssertEqual(requestedURL, document.fileURL)
            XCTAssertFalse(Thread.isMainThread)
            enteredResolver.fulfill()
            XCTAssertEqual(releaseResolver.wait(timeout: .now() + 5), .success)
            return ResolvedSecurityScopedBookmark(url: requestedURL, isStale: false)
        }

        let obsoleteURL = directory.appendingPathComponent("Obsolete.md")
        let obsolete = MarkdownDocument(
            displayName: "Obsolete.md", text: "", fileURL: obsoleteURL, savedText: "", loadedFileModificationDate: nil
        )
        let sessions: Set = [document.sessionID, obsolete.sessionID]
        let generations = ExternalChangeScanGeneration()
        let generation = generations.begin(for: Array(sessions), keeping: sessions)
        let scan = Task {
            await service.scanExternalChanges([document, obsolete], workspaceAccessURL: nil) {
                generations.isCurrent(generation, for: $0)
            }
        }
        await fulfillment(of: [enteredResolver], timeout: 10)
        // This represents an independent action while the bookmark still waits.
        do {
            defer { releaseResolver.signal() }
            _ = generations.begin(for: [obsolete.sessionID], keeping: sessions)
            try "External update".write(to: url, atomically: true, encoding: .utf8)
        }

        let results = await scan.value
        guard case .changed(_, let refreshed)? = results.first ?? nil else {
            return XCTFail("The worker should read the disk after resolving access")
        }
        XCTAssertEqual(refreshed?.text, "External update")
        XCTAssertEqual(results.count, 2)
        XCTAssertNil(results[1])
    }

    func testCancelledFileWatchIgnoresAResolvedBookmark() async {
        let url = URL(fileURLWithPath: "/tmp/Requested.md")
        let document = MarkdownDocument(
            displayName: "Requested.md", text: "", fileURL: url, savedText: "", loadedFileModificationDate: nil
        )
        let enteredResolver = expectation(description: "The watch reached the bookmark resolver")
        let releaseResolver = DispatchSemaphore(value: 0)
        let service = makeService(recorder: DocumentAccessRecorder()) { requestedURL in
            XCTAssertFalse(Thread.isMainThread)
            enteredResolver.fulfill()
            XCTAssertEqual(releaseResolver.wait(timeout: .now() + 5), .success)
            return ResolvedSecurityScopedBookmark(url: requestedURL, isStale: false)
        }

        let watch = Task { await service.resolveFileWatchURL(for: document) }
        await fulfillment(of: [enteredResolver], timeout: 10)
        watch.cancel()
        releaseResolver.signal()

        let resolvedURL = await watch.value
        XCTAssertNil(resolvedURL)
    }

    private func makeService(
        recorder: DocumentAccessRecorder,
        resolveBookmark: @escaping (URL) throws -> ResolvedSecurityScopedBookmark = { _ in
            throw SecurityScopedBookmarkStore.BookmarkError.bookmarkMissing
        }
    ) -> DocumentAccessService {
        DocumentAccessService(
            loadFile: recorder.load,
            saveFile: recorder.save,
            hasExternalChanges: recorder.hasExternalChanges,
            externalFileFingerprint: recorder.externalFileFingerprint,
            resolveBookmark: resolveBookmark,
            rememberBookmark: recorder.rememberBookmark,
            forgetBookmark: recorder.forgetBookmark,
            rememberRecentDocument: recorder.rememberRecentDocument,
            fileAccess: SecurityScopedFileAccess(
                startAccessing: recorder.startSecurityScopedAccess,
                stopAccessing: recorder.stopSecurityScopedAccess
            )
        )
    }
}

private enum SecurityScopedAccessEvent: Equatable {
    case start(URL)
    case stop(URL)
}

private final class DocumentAccessRecorder {
    private(set) var loadedURLs: [URL] = []
    private(set) var savedURLs: [URL] = []
    private(set) var sourceURLsBeforeSave: [URL?] = []
    private(set) var externalChangeCheckDocuments: [MarkdownDocument] = []
    private(set) var externalFingerprintDocuments: [MarkdownDocument] = []
    private(set) var rememberedBookmarkURLs: [URL] = []
    private(set) var forgottenBookmarkURLs: [URL] = []
    private(set) var recentDocumentURLs: [URL] = []
    private(set) var securityScopedAccessEvents: [SecurityScopedAccessEvent] = []
    var externalChangeResults: [URL: Bool] = [:]
    var externalFingerprints: [URL: ExternalFileFingerprint] = [:]
    var savedDocumentURL: URL?
    var loadError: Error?
    var bookmarkError: Error?
    var shouldStartSecurityScopedAccess = true

    func load(_ url: URL) throws -> MarkdownDocument {
        loadedURLs.append(url)
        if let loadError {
            throw loadError
        }
        return MarkdownDocument(
            displayName: url.lastPathComponent,
            text: "# Loaded\n",
            fileURL: url,
            savedText: "# Loaded\n",
            loadedFileModificationDate: Date(timeIntervalSince1970: 0)
        )
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        savedURLs.append(url)
        sourceURLsBeforeSave.append(document.fileURL)
        let writtenURL = savedDocumentURL ?? url
        document.fileURL = writtenURL
        document.displayName = writtenURL.lastPathComponent
        document.savedText = document.text
        document.loadedFileModificationDate = Date(timeIntervalSince1970: 1)
    }

    func hasExternalChanges(_ document: MarkdownDocument) throws -> Bool {
        externalChangeCheckDocuments.append(document)
        guard let url = document.fileURL else {
            return false
        }

        return externalChangeResults[url, default: false]
    }

    func externalFileFingerprint(_ document: MarkdownDocument) throws -> ExternalFileFingerprint? {
        externalFingerprintDocuments.append(document)
        guard let url = document.fileURL else {
            return nil
        }

        return externalFingerprints[url]
    }

    func rememberBookmark(_ url: URL) throws {
        rememberedBookmarkURLs.append(url)
        if let bookmarkError { throw bookmarkError }
    }

    func forgetBookmark(_ url: URL) {
        forgottenBookmarkURLs.append(url)
    }

    func rememberRecentDocument(_ url: URL) {
        recentDocumentURLs.append(url)
    }

    func startSecurityScopedAccess(_ url: URL) -> Bool {
        securityScopedAccessEvents.append(.start(url))
        return shouldStartSecurityScopedAccess
    }

    func stopSecurityScopedAccess(_ url: URL) {
        securityScopedAccessEvents.append(.stop(url))
    }
}

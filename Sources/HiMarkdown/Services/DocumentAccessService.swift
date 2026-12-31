import Foundation
import os
import OSLog

@MainActor
struct DocumentAccessService {
    private static let log = Logger(subsystem: "com.boyugou.himarkdown", category: "DocumentAccess")
    private nonisolated static let observationQueue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "com.himarkdown.document-observation"
        queue.qualityOfService = .utility
        queue.maxConcurrentOperationCount = 2
        return queue
    }()

    private let fileLoader: DocumentFileLoader
    private let saveFile: (inout MarkdownDocument, URL) throws -> Void
    private let saveFileAs: (inout MarkdownDocument, URL) throws -> Void
    private let checkExternalChanges: (MarkdownDocument) throws -> Bool
    private let makeExternalFileFingerprint: (MarkdownDocument) throws -> ExternalFileFingerprint?
    private let rememberBookmark: (URL) throws -> Void
    private let rememberRecentDocument: (URL) -> Void
    private let fileAccess: SecurityScopedFileAccess
    private let enclosingFolderAccessURL: (URL) -> URL?
    /// Security-scoped write access with the bookmark fallback, shared with the
    /// background autosave writer so both run the identical sandbox logic.
    private nonisolated let saveAccess: SecurityScopedSaveAccess

    init(
        fileService: MarkdownFileService = MarkdownFileService(),
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        recentDocumentRegistry: RecentDocumentRegistry = RecentDocumentRegistry(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()
    ) {
        self.init(
            loadFile: fileService.load,
            saveFile: fileService.save,
            hasExternalChanges: fileService.hasExternalChanges,
            externalFileFingerprint: fileService.externalFileFingerprint,
            resolveBookmark: bookmarkStore.resolveBookmark,
            rememberBookmark: bookmarkStore.remember,
            rememberRecentDocument: recentDocumentRegistry.remember,
            fileAccess: fileAccess,
            enclosingFolderAccessURL: bookmarkStore.enclosingFolderAccessURL,
            saveFileAs: { document, url in
                try fileService.saveAs(&document, to: url, syntaxOptions: EditorPreferences.currentMarkdownSyntax())
            }
        )
    }

    init(
        loadFile: @escaping (URL) throws -> MarkdownDocument,
        saveFile: @escaping (inout MarkdownDocument, URL) throws -> Void,
        hasExternalChanges: @escaping (MarkdownDocument) throws -> Bool,
        externalFileFingerprint: @escaping (MarkdownDocument) throws -> ExternalFileFingerprint? = { _ in nil },
        resolveBookmark: @escaping (URL) throws -> ResolvedSecurityScopedBookmark,
        rememberBookmark: @escaping (URL) throws -> Void,
        forgetBookmark: @escaping (URL) -> Void = { _ in },
        rememberRecentDocument: @escaping (URL) -> Void,
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        enclosingFolderAccessURL: @escaping (URL) -> URL? = { _ in nil },
        saveFileAs: ((inout MarkdownDocument, URL) throws -> Void)? = nil
    ) {
        self.saveFile = saveFile
        self.saveFileAs = saveFileAs ?? saveFile
        self.checkExternalChanges = hasExternalChanges
        self.makeExternalFileFingerprint = externalFileFingerprint
        self.rememberBookmark = rememberBookmark
        self.rememberRecentDocument = rememberRecentDocument
        self.fileAccess = fileAccess
        self.enclosingFolderAccessURL = enclosingFolderAccessURL
        let saveAccess = SecurityScopedSaveAccess(
            fileAccess: fileAccess,
            resolveBookmark: resolveBookmark,
            forgetBookmark: forgetBookmark
        )
        self.saveAccess = saveAccess
        self.fileLoader = DocumentFileLoader(
            fileAccess: fileAccess, bookmarkAccess: saveAccess, loadFile: loadFile, rememberBookmark: rememberBookmark
        )
    }

    func load(_ url: URL) throws -> MarkdownDocument {
        try fileLoader.load(url, didOpen: recordRecentDocument(_:))
    }

    /// Workspace rows and Markdown links name a path. Recent documents
    /// and restored sessions can instead follow an individual file’s bookmark.
    func loadAtPath(_ url: URL) throws -> MarkdownDocument {
        try fileLoader.load(url, requiresRequestedPath: true, didOpen: recordRecentDocument(_:))
    }

    /// Read the bytes and metadata together under the scope for this path.
    func reopen(_ document: MarkdownDocument, as encoding: ManualTextEncoding) throws -> MarkdownDocument? {
        guard let url = document.fileURL else { throw CocoaError(.fileNoSuchFile) }
        let accessURL = resolvedBookmarkIfAvailable(for: url)?.url ?? url
        let requested = url.canonicalDocumentPath
        return try fileAccess.withReadAccess(to: accessURL) { file in
            guard file.canonicalDocumentPath == requested else { throw CocoaError(.fileNoSuchFile) }
            let data = try Data(regularFileAt: file)
            let attributes = try? FileManager.default.attributesOfItem(atPath: file.path)
            return document.reopened(
                from: data, as: encoding, fileModificationDate: attributes?[.modificationDate] as? Date,
                identity: attributes.flatMap(DocumentDiskIdentity.init(attributes:))
            )
        }
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        try saveAccess.writeDocument(&document, to: url, save: saveFile, afterSave: rememberSuccessfulAccess(to:))
    }

    func saveAs(_ document: inout MarkdownDocument, to selectedURL: URL) throws {
        var copy = document
        if !copy.isAutosavedUntitled, let originalURL = copy.fileURL,
           let sourceBookmark = resolvedBookmarkIfAvailable(for: originalURL) {
            copy.fileURL = sourceBookmark.url
        }
        // The panel selected a specific destination. A previous bookmark for
        // that path may follow a different file if it has since been moved.
        try fileAccess.withAccess(to: selectedURL) {
            try saveFileAs(&copy, selectedURL)
            let writtenURL = copy.fileURL ?? selectedURL
            // The atomic file write is already committed. Failure to remember
            // the permission for a future launch cannot turn it into a failed save.
            do {
                try rememberBookmark(writtenURL)
            } catch {
                Self.log
                    .error("Could not persist access after Save As: \(error.localizedDescription, privacy: .private)")
            }
            recordRecentDocument(writtenURL)
        }
        document = copy
    }

    func autoSave(_ document: inout MarkdownDocument, to url: URL) throws {
        try saveAccess.writeDocument(&document, to: url, save: saveFile)
    }

    /// A `Sendable` autosave writer that runs the identical security-scoped write
    /// off the main actor (on `AutoSaveScheduler`'s serial IO queue), so the
    /// debounced per-keystroke autosave no longer blocks the main thread on
    /// `Data.write(...)` for a large document. The write uses the same
    /// `saveAccess` and file-write closure as ``autoSave(_:to:)``.
    func makeBackgroundAutoSaveWriter(
        untitledAutosaveURL: @escaping (MarkdownDocument) throws -> URL?
    ) -> BackgroundAutoSaveWriter {
        BackgroundAutoSaveWriter(
            saveAccess: saveAccess,
            saveFile: saveFile,
            untitledAutosaveURL: untitledAutosaveURL
        )
    }

    func hasExternalChanges(for document: MarkdownDocument) throws -> Bool {
        guard let target = resolvedExternalChangeTarget(for: document) else {
            return false
        }

        return try fileAccess.withAccess(to: target.documentToCheck.fileURL ?? target.originalURL) {
            try checkExternalChanges(target.documentToCheck)
        }
    }

    func externalChangeWarning(for document: MarkdownDocument) throws -> ExternalChangeWarning? {
        guard let target = resolvedExternalChangeTarget(for: document) else {
            return nil
        }

        let fingerprint = try fileAccess.withAccess(to: target.documentToCheck.fileURL ?? target.originalURL) {
            try makeExternalFileFingerprint(target.documentToCheck)
        }

        return fingerprint.map { ExternalChangeWarning(url: target.originalURL, fingerprint: $0) }
    }

    /// Bookmark resolution can touch another volume before the coordinated
    /// read begins. Keep the entire observation on the file worker.
    func scanExternalChanges(
        _ documents: [MarkdownDocument], workspaceAccessURL: URL?,
        isCurrent: @escaping @Sendable (UUID) -> Bool
    ) async -> [ExternalChangeProbeOutcome?] {
        await performObservation(cancellingWith: []) {
            documents.map { document in
                let session = document.sessionID
                guard isCurrent(session),
                      let target = self.resolvedExternalChangeTarget(
                          for: document,
                          workspaceAccessURL: workspaceAccessURL
                      ),
                      isCurrent(session) else { return nil }
                return ExternalChangeProbe.run(target)
            }
        }
    }

    func resolveFileWatchURL(for document: MarkdownDocument) async -> URL? {
        guard !Task.isCancelled else { return nil }
        let url = await performObservation(cancellingWith: URL?.none) {
            self.resolvedExternalChangeTarget(for: document)?.documentToCheck.fileURL
        }
        return Task.isCancelled ? nil : url
    }

    private func performObservation<Result: Sendable>(
        cancellingWith cancelledResult: Result, _ work: @escaping @Sendable () -> Result
    ) async -> Result {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                Self.observationQueue.addOperation {
                    let result = cancelled.withLock { $0 } ? cancelledResult : work()
                    continuation.resume(returning: result)
                }
            }
        } onCancel: {
            cancelled.withLock { $0 = true }
        }
    }

    private nonisolated func resolvedExternalChangeTarget(
        for document: MarkdownDocument, workspaceAccessURL: URL? = nil
    ) -> ResolvedExternalChangeTarget? {
        guard let url = document.fileURL else { return nil }
        var documentToCheck = document
        documentToCheck.fileURL = resolvedBookmarkIfAvailable(for: url)?.url ?? url
        return ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: documentToCheck,
            workspaceAccessURL: workspaceAccessURL
        )
    }

    private nonisolated func resolvedBookmarkIfAvailable(for url: URL) -> ResolvedSecurityScopedBookmark? {
        saveAccess.resolvedBookmarkIfAvailable(for: url)
    }

    private func rememberSuccessfulAccess(to url: URL) throws {
        try rememberBookmark(url)
        recordRecentDocument(url)
    }

    /// Gives the file of an open document another place, with the access that the
    /// person once gave to it or to a folder around it.
    var mover: DocumentFileMover {
        DocumentFileMover(
            accessURLs: { [enclosingFolderAccessURL, saveAccess] file in
                [enclosingFolderAccessURL(file), saveAccess.resolvedBookmarkIfAvailable(for: file)?.url]
                    .compactMap(\.self)
            },
            fileAccess: fileAccess,
            rememberAccess: { [rememberBookmark] in try? rememberBookmark($0) }
        )
    }

    private func recordRecentDocument(_ url: URL) {
        rememberRecentDocument(url)
        RecentDocumentsStore.shared.record(url)
    }
}

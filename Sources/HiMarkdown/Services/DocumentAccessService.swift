import Foundation
import OSLog

@MainActor
struct DocumentAccessService {
    private static let log = Logger(subsystem: "com.boyugou.himarkdown", category: "DocumentAccess")
    private let fileLoader: DocumentFileLoader
    private let saveFile: (inout MarkdownDocument, URL) throws -> Void
    private let saveFileAs: (inout MarkdownDocument, URL) throws -> Void
    private let checkExternalChanges: (MarkdownDocument) throws -> Bool
    private let makeExternalFileFingerprint: (MarkdownDocument) throws -> ExternalFileFingerprint?
    private let rememberBookmark: (URL) throws -> Void
    private let rememberRecentDocument: (URL) -> Void
    private let fileAccess: SecurityScopedFileAccess
    /// Security-scoped write access with the bookmark fallback, shared with the
    /// background autosave writer so both run the identical sandbox logic.
    private let saveAccess: SecurityScopedSaveAccess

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
        saveFileAs: ((inout MarkdownDocument, URL) throws -> Void)? = nil
    ) {
        self.saveFile = saveFile
        self.saveFileAs = saveFileAs ?? saveFile
        self.checkExternalChanges = hasExternalChanges
        self.makeExternalFileFingerprint = externalFileFingerprint
        self.rememberBookmark = rememberBookmark
        self.rememberRecentDocument = rememberRecentDocument
        self.fileAccess = fileAccess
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

    /// Reads the raw bytes of `url` under security-scoped access, for
    /// re-decoding a file with an explicitly chosen encoding ("Reopen with
    /// Encoding"). Unlike `load`, it does not interpret the bytes as text.
    func readData(at url: URL) throws -> Data {
        let resolvedBookmark = resolvedBookmarkIfAvailable(for: url)
        let accessURL = resolvedBookmark?.url ?? url
        return try fileAccess.withAccess(to: accessURL) {
            try Data(contentsOf: accessURL)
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
                Self.log.error("Could not persist access after Save As: \(error.localizedDescription, privacy: .private)")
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

    /// Resolves `document`'s security-scoped bookmark on the main actor and
    /// bundles the inputs an external-change check needs into a `Sendable`
    /// value, so the byte read + decode + compare can run off the main actor
    /// (see ``ExternalChangeProbe``). `nil` for a document with no file on disk
    /// yet — there is nothing to compare against.
    ///
    /// The returned `documentToCheck` carries the bookmark-resolved URL in
    /// `fileURL` (the URL whose scope the read holds); `originalURL` is the
    /// document's own file URL, which the resulting warning reports so the alert
    /// names the file the user knows. This is the same resolution
    /// ``hasExternalChanges(for:)`` and ``externalChangeWarning(for:)`` perform
    /// inline, factored out so the on-main resolution and the off-main read are
    /// separable.
    func resolvedExternalChangeTarget(
        for document: MarkdownDocument, workspaceAccessURL: URL? = nil
    ) -> ResolvedExternalChangeTarget? {
        guard let url = document.fileURL else {
            return nil
        }

        let resolvedBookmark = resolvedBookmarkIfAvailable(for: url)
        var documentToCheck = document
        documentToCheck.fileURL = resolvedBookmark?.url ?? url
        return ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: documentToCheck,
            workspaceAccessURL: workspaceAccessURL
        )
    }

    private func resolvedBookmarkIfAvailable(for url: URL) -> ResolvedSecurityScopedBookmark? {
        saveAccess.resolvedBookmarkIfAvailable(for: url)
    }

    private func rememberSuccessfulAccess(to url: URL) throws {
        try rememberBookmark(url)
        recordRecentDocument(url)
    }

    private func recordRecentDocument(_ url: URL) {
        rememberRecentDocument(url)
        RecentDocumentsStore.shared.record(url)
    }
}

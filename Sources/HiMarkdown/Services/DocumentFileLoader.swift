import Foundation

/// The disk portion of opening a document, usable on the launch worker
/// without constructing the window's AppKit recent-document registry.
struct DocumentFileLoader {
    let fileAccess: SecurityScopedFileAccess
    let bookmarkAccess: SecurityScopedSaveAccess
    let loadFile: (URL) throws -> MarkdownDocument
    let rememberBookmark: (URL) throws -> Void

    init(
        fileAccess: SecurityScopedFileAccess,
        bookmarkAccess: SecurityScopedSaveAccess,
        loadFile: @escaping (URL) throws -> MarkdownDocument,
        rememberBookmark: @escaping (URL) throws -> Void
    ) {
        self.fileAccess = fileAccess
        self.bookmarkAccess = bookmarkAccess
        self.loadFile = loadFile
        self.rememberBookmark = rememberBookmark
    }

    init(maxBytes: Int = .max) {
        let fileAccess = SecurityScopedFileAccess()
        let bookmarks = SecurityScopedBookmarkStore()
        let files = MarkdownFileService(fileAccess: fileAccess)
        self.init(
            fileAccess: fileAccess,
            bookmarkAccess: SecurityScopedSaveAccess(
                fileAccess: fileAccess, resolveBookmark: bookmarks.resolveBookmark, forgetBookmark: { _ in }
            ),
            loadFile: { try files.load($0, maxBytes: maxBytes) },
            rememberBookmark: bookmarks.remember
        )
    }

    func load(
        _ url: URL, requiresRequestedPath: Bool = false, didOpen: (URL) -> Void = { _ in }
    ) throws -> MarkdownDocument {
        let resolved = bookmarkAccess.resolvedBookmarkIfAvailable(for: url)
        let requestedPath = requiresRequestedPath ? url.canonicalDocumentPath : nil
        let bookmark = resolved.flatMap { candidate in
            requestedPath == nil || candidate.url.canonicalDocumentPath == requestedPath ? candidate : nil
        }
        let accessURL = bookmark?.url ?? url
        return try fileAccess.withAccess(to: accessURL) {
            let document = try loadFile(accessURL)
            if let requestedPath, document.fileURL?.canonicalDocumentPath != requestedPath {
                // A coordinated read can follow a move after the bookmark was resolved.
                throw CocoaError(.fileReadNoSuchFile)
            }
            try rememberBookmark(accessURL)
            didOpen(accessURL)
            if bookmark?.isStale == true {
                try rememberBookmark(accessURL)
            }
            return document
        }
    }
}

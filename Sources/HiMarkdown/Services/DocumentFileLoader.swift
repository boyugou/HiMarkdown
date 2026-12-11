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

    init() {
        let fileAccess = SecurityScopedFileAccess()
        let bookmarks = SecurityScopedBookmarkStore()
        self.init(
            fileAccess: fileAccess,
            bookmarkAccess: SecurityScopedSaveAccess(
                fileAccess: fileAccess, resolveBookmark: bookmarks.resolveBookmark, forgetBookmark: { _ in }
            ),
            loadFile: MarkdownFileService(fileAccess: fileAccess).load,
            rememberBookmark: bookmarks.remember
        )
    }

    func load(_ url: URL, didOpen: (URL) -> Void = { _ in }) throws -> MarkdownDocument {
        let bookmark = bookmarkAccess.resolvedBookmarkIfAvailable(for: url)
        let accessURL = bookmark?.url ?? url
        return try fileAccess.withAccess(to: accessURL) {
            let document = try loadFile(accessURL)
            try rememberBookmark(accessURL)
            didOpen(accessURL)
            if bookmark?.isStale == true {
                try rememberBookmark(accessURL)
            }
            return document
        }
    }
}

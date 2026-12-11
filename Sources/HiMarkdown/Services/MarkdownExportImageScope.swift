import Foundation

/// Holds document access and any previously authorized enclosing folder
/// while the exporter loads local assets from disk.
enum MarkdownExportImageScope {
    static func holdingDocumentScope<T>(
        for documentURL: URL?,
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        _ operation: () -> T
    ) -> T {
        let urls = accessURLs(for: documentURL, bookmarkStore: bookmarkStore)
        guard let document = urls.first else { return operation() }
        return fileAccess.withAccess(to: document) {
            if urls.count == 2 { return fileAccess.withAccess(to: urls[1], operation) }
            return operation()
        }
    }

    @MainActor
    static func holdingDocumentScope<T>(
        for documentURL: URL?, _ operation: @MainActor () async -> T
    ) async -> T {
        // EPUB reads assets on a worker after rendering diagrams. The scoped
        // URLs remain live for that asynchronous export and then are released.
        let active = accessURLs(for: documentURL, bookmarkStore: SecurityScopedBookmarkStore())
            .filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in active.reversed() { url.stopAccessingSecurityScopedResource() } }
        return await operation()
    }

    private static func accessURLs(for documentURL: URL?, bookmarkStore: SecurityScopedBookmarkStore) -> [URL] {
        guard let documentURL else { return [] }
        let scopedURL = (try? bookmarkStore.resolveBookmark(for: documentURL))?.url ?? documentURL
        if let folder = bookmarkStore.enclosingFolderAccessURL(for: scopedURL), scopedURL != folder {
            return [scopedURL, folder]
        }
        return [scopedURL]
    }
}

import Foundation
import PlatformKit

/// Holds the permissions that the editor can use to read local assets.
enum MarkdownExportImageScope {
    static func holdingDocumentScope<T>(
        for documentURL: URL?,
        workspaceFolderURL: URL? = nil,
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess(),
        _ operation: () -> T
    ) -> T {
        let urls = accessURLs(for: documentURL, workspaceFolderURL: workspaceFolderURL, bookmarkStore: bookmarkStore)
        return fileAccess.withAccess(to: urls, operation)
    }

    @MainActor
    static func holdingDocumentScope<T>(
        for documentURL: URL?, workspaceFolderURL: URL? = nil, _ operation: @MainActor () async -> T
    ) async -> T {
        // EPUB reads assets after rendering diagrams. Keep the captured grants
        // active through its asynchronous export.
        let active = accessURLs(
            for: documentURL, workspaceFolderURL: workspaceFolderURL, bookmarkStore: SecurityScopedBookmarkStore()
        ).filter { $0.startAccessingSecurityScopedResource() }
        defer { for url in active.reversed() { url.stopAccessingSecurityScopedResource() } }
        return await operation()
    }

    static func readAsset(
        at url: URL,
        bookmarkStore: SecurityScopedBookmarkStore = SecurityScopedBookmarkStore(),
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()
    ) -> Data? {
        func read() -> Data? {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return nil }
            return try? Data(regularFileAt: url)
        }
        if let bytes = read() { return bytes }
        guard let folder = bookmarkStore.enclosingFolderAccessURL(for: url) else { return nil }
        return fileAccess.withAccess(to: folder, read)
    }

    static let assetReader: @Sendable (URL) -> Data? = { readAsset(at: $0) }

    private static func accessURLs(
        for documentURL: URL?, workspaceFolderURL: URL?, bookmarkStore: SecurityScopedBookmarkStore
    ) -> [URL] {
        var urls: [URL] = []
        if let documentURL {
            let restored = try? bookmarkStore.resolveBookmark(for: documentURL)
            let currentPath = documentURL.canonicalDocumentPath
            let document = restored
                .flatMap { $0.url.canonicalDocumentPath == currentPath ? $0.url : nil } ?? documentURL
            urls.append(document)
            if let folder = bookmarkStore.enclosingFolderAccessURL(for: document), document.path != folder.path {
                urls.append(folder)
            }
        }
        // Save As can move a note outside the workspace while its image
        // references still point into the previously authorized folder.
        if let workspaceFolderURL,
           !urls.contains(where: { $0.standardizedFileURL.path == workspaceFolderURL.standardizedFileURL.path }) {
            urls.append(workspaceFolderURL)
        }
        return urls
    }
}

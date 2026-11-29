import Foundation

/// Holds the document folder's security scope around an export step that reads
/// local images. In a sandboxed build a bookmark-restored document's sibling
/// images are readable only while the document's scope is held (invariant #4),
/// but export reads them through `Data(contentsOf:)` in the Foundation-only
/// `MarkdownExportImageInliner`, which cannot reach the scope. Each export command
/// resolves the document's bookmark and holds its scope here instead. A no-op
/// when there is no document URL (an unsaved document has no local images to
/// resolve) or when the URL is not security-scoped (a plain debug-build path,
/// where `startAccessing` returns false and the read works unscoped).
enum MarkdownExportImageScope {
    static func holdingDocumentScope<T>(for documentURL: URL?, _ operation: () -> T) -> T {
        guard let documentURL else { return operation() }
        let scopedURL = ((try? SecurityScopedBookmarkStore().resolveBookmark(for: documentURL))?.url) ?? documentURL
        return SecurityScopedFileAccess().withAccess(to: scopedURL, operation)
    }
}

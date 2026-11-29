import Foundation
import QuickLookUI
import UniformTypeIdentifiers
import MarkdownExport

/// Quick Look preview generator for `.md` files. Reuses the app's HTML export
/// pipeline to render the document to a self-contained HTML page (math inlined
/// as offline SVG, local images inlined as `data:` URIs, no network refs) and
/// hands it back as an HTML data reply for the system to display — the same
/// WYSIWYG-ish rendering the app's "Export to HTML" produces, instead of the
/// generic plain-text preview.
///
/// Data-based preview extensions subclass `QLPreviewProvider` and conform to
/// `QLPreviewingController`; the system calls `providePreview(for:)`. The HTML
/// build is `@MainActor` (the math pre-renderer owns a non-thread-safe
/// `JSContext`), so the async form awaits it on the main actor.
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let source = PreviewProvider.readSource(url)
        let title = url.deletingPathExtension().lastPathComponent
        let html = await QuickLookPreviewHTML.selfContainedHTML(source: source, title: title, fileURL: url)
        let data = Data(html.utf8)

        let reply = QLPreviewReply(
            dataOfContentType: .html,
            contentSize: CGSize(width: 900, height: 640)
        ) { (_: QLPreviewReply) in
            data
        }
        reply.stringEncoding = .utf8
        reply.title = title
        return reply
    }

    /// Reads the document as text, tolerating a non-UTF-8 encoding by falling
    /// back to a lossy interpretation so the preview still renders.
    static func readSource(_ url: URL) -> String {
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) { return utf8 }
        if let data = try? Data(contentsOf: url) {
            return String(decoding: data, as: UTF8.self)
        }
        return ""
    }
}

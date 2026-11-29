import AppKit
import QuickLookThumbnailing
import MarkdownExport

/// Quick Look thumbnail generator for `.md` files. Draws a cheap synthetic
/// "document page" (title + dimmed body lines) with Core Graphics rather than
/// snapshotting a rendered WebView, because Finder requests thumbnails in bulk
/// while scrolling and each must be fast to produce.
final class ThumbnailProvider: QLThumbnailProvider {
    override func provideThumbnail(
        for request: QLFileThumbnailRequest,
        _ handler: @escaping (QLThumbnailReply?, Error?) -> Void
    ) {
        let source = ThumbnailProvider.readSource(request.fileURL)
        let content = QuickLookThumbnailContent.content(from: source)
        let canvas = QuickLookThumbnailLayout.pageCanvasSize(fitting: request.maximumSize)

        let reply = QLThumbnailReply(contextSize: canvas) { () -> Bool in
            let layout = QuickLookThumbnailLayout.compute(
                canvasSize: canvas,
                requestedBodyLines: content.bodyLines.count
            )
            let image = ThumbnailPageRenderer.image(content: content, layout: layout, size: canvas)
            image.draw(in: CGRect(origin: .zero, size: canvas))
            return true
        }
        handler(reply, nil)
    }

    /// Reads the document as text, tolerating a non-UTF-8 encoding by falling
    /// back to a lossy interpretation (the thumbnail only needs approximate
    /// text, not byte fidelity).
    static func readSource(_ url: URL) -> String {
        if let utf8 = try? String(contentsOf: url, encoding: .utf8) { return utf8 }
        if let data = try? Data(contentsOf: url) {
            return String(decoding: data, as: UTF8.self)
        }
        return ""
    }
}

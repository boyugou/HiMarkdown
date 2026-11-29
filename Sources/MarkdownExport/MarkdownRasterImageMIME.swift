import Foundation

/// Raster image MIME types by file extension, shared by the export
/// surfaces so the tables cannot drift. `exportSafe` is the subset the
/// HTML sanitizer's data:-URL allow-list accepts — the data:-URI inliner
/// must not emit types a sanitization round trip would strip to `#`.
public enum MarkdownRasterImageMIME {
    public static func mimeType(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        case "tif", "tiff": return "image/tiff"
        case "heic": return "image/heic"
        default: return nil
        }
    }

    public static func exportSafeMimeType(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "bmp": return "image/bmp"
        default: return nil
        }
    }
}

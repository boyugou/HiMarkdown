import AppKit
import MarkdownExport
import PlatformKit
import UniformTypeIdentifiers

/// Copies image files into a sibling `assets/` folder next to a Markdown
/// document and reports the relative path to embed as `![](relative)`.
///
/// Two entry points: `importImage(at:alongside:)` for image files already on
/// disk (typically drag-and-drop sources from Finder), and
/// `saveImageData(_:suggestedExtension:alongside:)` for raw image bytes
/// (typically from `NSPasteboard`). Both return `nil` when `documentURL` is
/// `nil`, signalling the caller to fall back to an alternative flow (the
/// unsaved document case has no on-disk anchor for the assets folder).
enum MarkdownImageImporter {
    /// Recognized image file extensions, lowercased.
    private static let supportedExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "tif", "tiff", "webp", "heic", "heif", "bmp", "svg"
    ]

    /// Copies `sourceImageURL` into `<documentFolder>/assets/`, creating the
    /// folder if needed, and returns the relative path to embed in Markdown
    /// (typically `assets/<filename>`). Resolves filename collisions by
    /// appending `-1`, `-2`, etc. to the stem. Returns `nil` when
    /// `documentURL` is `nil` or copying fails.
    static func importImage(
        at sourceImageURL: URL,
        alongside documentURL: URL?,
        folderName: String = "assets",
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()
    ) -> String? {
        guard let documentURL else {
            return nil
        }
        // Hold the document's security scope while writing the sibling assets
        // folder: in a sandboxed build a bookmark-restored document is only
        // writable while its scope is held, so an unscoped copy would fail and
        // silently degrade to an in-place reference (invariant #4). Mirrors
        // DocumentAccessService.save / autoSave.
        return fileAccess.withAccess(to: documentFolderAccessURL(for: documentURL)) {
            let assetsFolder = documentURL.deletingLastPathComponent().appendingPathComponent(
                folderName,
                isDirectory: true
            )
            guard ensureFolderExists(assetsFolder, for: documentURL) else {
                return nil
            }

            let destination = uniqueDestination(
                in: assetsFolder,
                stem: sourceImageURL.deletingPathExtension().lastPathComponent,
                extension: sourceImageURL.pathExtension
            )

            // Hold the SOURCE image's own scope around the read too: a drag from
            // outside the document folder (a bookmark-restored URL) is readable only
            // while its scope is held. Harmless for a plain drag URL, whose access
            // the drag already grants (startAccessing returns false, no stop).
            let didCopy = fileAccess.withAccess(to: sourceImageURL) {
                guard !sourceImageURL.isKnownNonregularFile else { return false }
                return (try? FileManager.default.copyItem(at: sourceImageURL, to: destination)) != nil
            }
            guard didCopy else {
                return nil
            }

            return relativePath(of: destination, from: documentURL.deletingLastPathComponent())
        }
    }

    /// Writes `data` to a timestamped file in `<documentFolder>/assets/`
    /// using `suggestedExtension` (e.g., `png`, `tiff`). Returns the relative
    /// path to embed in Markdown, or `nil` when `documentURL` is `nil` or
    /// writing fails.
    static func saveImageData(
        _ data: Data,
        suggestedExtension: String,
        alongside documentURL: URL?,
        folderName: String = "assets",
        fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()
    ) -> String? {
        guard let documentURL else {
            return nil
        }
        // See importImage: hold the document's security scope around the write.
        return fileAccess.withAccess(to: documentFolderAccessURL(for: documentURL)) {
            let assetsFolder = documentURL.deletingLastPathComponent().appendingPathComponent(
                folderName,
                isDirectory: true
            )
            guard ensureFolderExists(assetsFolder, for: documentURL) else {
                return nil
            }

            let ext = suggestedExtension.isEmpty ? "png" : suggestedExtension
            let stem = "pasted-\(timestamp())"
            let destination = uniqueDestination(in: assetsFolder, stem: stem, extension: ext)

            do {
                try data.write(to: destination, options: .atomic)
            } catch {
                return nil
            }

            return relativePath(of: destination, from: documentURL.deletingLastPathComponent())
        }
    }

    /// The URL whose security scope must be held to write the document's sibling
    /// assets folder: the document's resolved security-scoped bookmark when one is
    /// stored, else the bare document URL (unsandboxed builds, or a never-bookmarked
    /// file). Resolution failures fall back to the bare URL.
    private static func documentFolderAccessURL(for documentURL: URL) -> URL {
        ((try? SecurityScopedBookmarkStore().resolveBookmark(for: documentURL))?.url) ?? documentURL
    }

    /// Returns `true` when `url` points to a file the importer recognizes as
    /// an image (by extension and, when available, by `UTType` conformance).
    static func isImageURL(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if supportedExtensions.contains(ext) {
            return true
        }

        if let type = UTType(filenameExtension: ext), type.conforms(to: .image) {
            return true
        }

        return false
    }

    /// Makes the folder for pictures, but not the one of the document: when that is gone, it can
    /// be in the Trash, and nothing may take its place.
    private static func ensureFolderExists(_ url: URL, for document: URL) -> Bool {
        guard document.deletingLastPathComponent().isDirectoryOnDisk else { return false }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return true
        } catch {
            return false
        }
    }

    private static func uniqueDestination(in folder: URL, stem: String, extension ext: String) -> URL {
        let safeStem = stem.isEmpty ? "image" : stem
        let candidate = folder.appendingPathComponent(makeFilename(stem: safeStem, extension: ext))
        guard FileManager.default.fileExists(atPath: candidate.path) else {
            return candidate
        }

        var counter = 1
        while true {
            let next = folder.appendingPathComponent(makeFilename(stem: "\(safeStem)-\(counter)", extension: ext))
            if !FileManager.default.fileExists(atPath: next.path) {
                return next
            }
            counter += 1
        }
    }

    private static func makeFilename(stem: String, extension ext: String) -> String {
        ext.isEmpty ? stem : "\(stem).\(ext)"
    }

    private static func relativePath(of fileURL: URL, from baseURL: URL) -> String {
        let fileComponents = fileURL.standardizedFileURL.pathComponents
        let baseComponents = baseURL.standardizedFileURL.pathComponents

        var sharedPrefix = 0
        while sharedPrefix < fileComponents.count,
              sharedPrefix < baseComponents.count,
              fileComponents[sharedPrefix] == baseComponents[sharedPrefix] {
            sharedPrefix += 1
        }

        let parentHops = Array(repeating: "..", count: Swift.max(0, baseComponents.count - sharedPrefix))
        let descent = Array(fileComponents.dropFirst(sharedPrefix))
        return (parentHops + descent).joined(separator: "/")
    }

    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: Date())
    }

    /// A `data:<mime>;base64,<payload>` URL for `url`, or nil when the file can't
    /// be read or its type isn't an export-safe raster image. Only the raster
    /// types `sanitizeURL` admits as `data:` URLs are embedded; SVG and unknown
    /// types return nil so the caller falls back to copying (an embedded SVG /
    /// unknown data URL would be stripped by export sanitization).
    static func base64DataURL(for url: URL) -> String? {
        guard let mime = exportSafeRasterMimeType(forExtension: url.pathExtension),
              let data = try? Data(regularFileAt: url),
              !data.isEmpty else {
            return nil
        }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// A `data:<mime>;base64,<payload>` URL for raw image `data` whose type is
    /// named by `suggestedExtension` (e.g. `png`), or nil when the type isn't an
    /// export-safe raster image or the data is empty. The in-memory counterpart
    /// of `base64DataURL(for:)` for pasteboard bytes that have no source file.
    static func base64DataURL(forData data: Data, suggestedExtension ext: String) -> String? {
        guard let mime = exportSafeRasterMimeType(forExtension: ext.isEmpty ? "png" : ext),
              !data.isEmpty else {
            return nil
        }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// The MIME type for `ext` if it is one of the raster image types
    /// `sanitizeURL` permits in a `data:` URL, else nil.
    static func exportSafeRasterMimeType(forExtension ext: String) -> String? {
        MarkdownRasterImageMIME.exportSafeMimeType(forExtension: ext)
    }
}

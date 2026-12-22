import Foundation
import MarkdownCore
import MarkdownExport
import MarkdownRender

/// What sharing a document hands over: the Markdown file and the local images it
/// shows. The file alone would arrive with every picture missing.
enum DocumentSharePackage {
    /// Images beside the document travel as separate files, which keeps their
    /// names and lets each app decide how to present them. Images in other
    /// folders need their folder structure, so those documents become an archive.
    static func items(for documentURL: URL, source: String) throws -> [URL] {
        let document = documentURL.standardizedFileURL
        let folder = document.deletingLastPathComponent()
        let images = localImages(in: source, folder: folder)
        guard !images.isEmpty else { return [documentURL] }
        guard images.contains(where: { $0.deletingLastPathComponent() != folder }) else {
            return [documentURL] + images
        }
        return [try archive([document] + images, named: document.deletingPathExtension().lastPathComponent)]
    }

    static func localImages(in source: String, folder: URL) -> [URL] {
        var found: [URL] = []
        // The exporter already knows every way a document can refer to an image,
        // including raw HTML and pictures inside links.
        _ = MarkdownExportImageInliner.inlineLocalImages(
            in: MarkdownHTMLExporter.htmlBody(from: source),
            imageBaseURL: folder,
            imageRootURL: MarkdownImageRootURL.resolved(forSource: source, documentBaseURL: folder),
            readImage: { url in
                found.append(url.standardizedFileURL)
                return nil
            }
        )
        // The exporter works from the end of the page to its start.
        var seen: Set<URL> = []
        return found.reversed().filter {
            seen.insert($0).inserted && FileManager.default.isReadableFile(atPath: $0.path)
        }
    }

    private static func archive(_ files: [URL], named name: String) throws -> URL {
        let root = commonFolder(of: files)
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("Exports", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let staging = work.appendingPathComponent(name.isEmpty ? "Document" : name, isDirectory: true)
        defer { try? manager.removeItem(at: staging) }
        for file in files {
            let relative = file.pathComponents.dropFirst(root.count)
            let target = relative.reduce(staging) { $0.appendingPathComponent($1) }
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: file, to: target)
        }
        let result = work.appendingPathComponent(staging.lastPathComponent).appendingPathExtension("zip")
        var coordination: NSError?
        var failure: Error?
        // Reading a folder "for uploading" is the system's way to make a zip.
        NSFileCoordinator().coordinate(readingItemAt: staging, options: .forUploading, error: &coordination) { zip in
            do { try manager.copyItem(at: zip, to: result) } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }
        return result
    }

    /// The deepest folder that holds every file, as path components.
    private static func commonFolder(of files: [URL]) -> [String] {
        let folders = files.map { $0.deletingLastPathComponent().pathComponents }
        return folders.dropFirst().reduce(folders[0]) { shared, folder in
            Array(zip(shared, folder).prefix { $0 == $1 }.map(\.0))
        }
    }
}

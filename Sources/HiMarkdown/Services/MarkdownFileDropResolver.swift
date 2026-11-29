import AppKit

enum MarkdownFileDropResolver {
    static func fileURL(from pasteboard: NSPasteboard) -> URL? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        return urls.first(where: isSupportedFileURL)
    }

    static func isSupportedFileURL(_ url: URL) -> Bool {
        guard url.isFileURL else {
            return false
        }
        // Share the folder browser's set so a file that is visible and openable
        // in the sidebar (`.mkdn`/`.markdn` included) is not silently rejected
        // when dragged in or opened via Finder "Open With".
        return WorkspaceFolderTree.markdownExtensions.contains(url.pathExtension.lowercased())
    }
}

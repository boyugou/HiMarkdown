import AppKit

enum MarkdownImageDropResolver {
    static func imageURL(from pasteboard: NSPasteboard) -> URL? {
        let urls = pasteboard.readObjects(forClasses: [NSURL.self]) as? [URL] ?? []
        return urls.first(where: isSupportedImageURL)
    }

    static func isSupportedImageURL(_ url: URL) -> Bool {
        guard url.isFileURL else {
            return false
        }

        return MarkdownImageImporter.isImageURL(url)
    }

    static func markdownImageMarkup(for imageURL: URL, documentURL: URL?, altText: String? = nil) -> String {
        let altText = MarkdownImageAltText.normalizedOptional(altText)
            ?? MarkdownImageAltText.normalized(imageURL.deletingPathExtension().lastPathComponent)
        let path = markdownPath(for: imageURL, documentURL: documentURL)
        return "![\(altText)](\(path))"
    }

    private static func markdownPath(for imageURL: URL, documentURL: URL?) -> String {
        guard let documentURL else {
            let path = imageURL.path(percentEncoded: false)
            return path.addingPercentEncoding(withAllowedCharacters: .hiMarkdownURLPathAllowed) ?? path
        }

        let baseURL = documentURL.deletingLastPathComponent()
        let relativePath = imageURL.standardizedFileURL.pathComponents
            .relativePath(from: baseURL.standardizedFileURL.pathComponents)
        return relativePath.addingPercentEncoding(withAllowedCharacters: .hiMarkdownURLPathAllowed) ?? relativePath
    }
}

private extension Array where Element == String {
    func relativePath(from baseComponents: [String]) -> String {
        var sharedPrefixCount = 0
        while sharedPrefixCount < count,
              sharedPrefixCount < baseComponents.count,
              self[sharedPrefixCount] == baseComponents[sharedPrefixCount] {
            sharedPrefixCount += 1
        }

        let parentReferences = Array(repeating: "..", count: Swift.max(0, baseComponents.count - sharedPrefixCount))
        let remainingPath = Array(self.dropFirst(sharedPrefixCount))
        return (parentReferences + remainingPath).joined(separator: "/")
    }
}

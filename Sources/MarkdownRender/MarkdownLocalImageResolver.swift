import Foundation

/// THE local-image destination resolution, shared by the editor renderer
/// and the exporters (DOCX embedding, HTML/PDF/PNG data:-URI inlining).
/// Accepts percent-encoded bare paths, `file:` URLs, paths rooted by a
/// front-matter `root-url`, and relative paths against the document's
/// folder. One shared resolver keeps the editor and exporters in agreement,
/// so a root-url document that renders its images in the editor also embeds
/// them on export rather than degrading to alt text.
public enum MarkdownLocalImageResolver {
    /// - Parameters:
    ///   - rootURL: front-matter `root-url` base for `/`-rooted paths
    ///     (`MarkdownImageRootURL.resolved`), or nil.
    ///   - requireReadable: exporters resolve only files they can actually
    ///     read (a broken reference degrades to alt text); the editor keeps
    ///     unreadable URLs so its placeholder messaging can name the file.
    public static func resolve(
        destination: String,
        imageBaseURL: URL?,
        rootURL: URL? = nil,
        requireReadable: Bool = false
    ) -> URL? {
        guard !destination.isEmpty else { return nil }
        let decoded = destination.removingPercentEncoding ?? destination

        var resolved: URL?
        if let url = URL(string: destination), let scheme = url.scheme {
            guard scheme == "file" || (url.isFileURL && url.path(percentEncoded: false).hasPrefix("/")) else {
                return nil
            }
            // A file: URL with a remote host (`file://server/share`) reads from
            // a network mount / forces authentication when fetched by preview
            // loading or export embedding. Only local file URLs (empty or
            // localhost host) are valid image sources — mirrors the link
            // resolver's host filtering.
            let host = url.host?.lowercased()
            guard host == nil || host == "" || host == "localhost" else {
                return nil
            }
            resolved = url.standardizedFileURL
        } else if decoded.hasPrefix("/") {
            // With a front-matter `root-url`, an absolute-rooted path
            // resolves below that directory (the website convention)
            // instead of against the filesystem root.
            if let rooted = MarkdownImageRootURL.imageURL(forRootedDestination: decoded, rootURL: rootURL) {
                resolved = rooted
            } else {
                resolved = URL(fileURLWithPath: decoded).standardizedFileURL
            }
        } else if let imageBaseURL {
            resolved = imageBaseURL.appendingPathComponent(decoded).standardizedFileURL
        }

        guard let resolved else { return nil }
        if requireReadable, !FileManager.default.isReadableFile(atPath: resolved.path) {
            return nil
        }
        return resolved
    }
}

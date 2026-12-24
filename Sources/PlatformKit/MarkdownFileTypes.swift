import Foundation

/// The files that both apps list and open as Markdown documents.
public enum MarkdownFileTypes {
    /// The usual one first.
    public static let orderedExtensions = ["md", "markdown", "mdown", "mkd", "mkdn", "markdn", "txt"]
    public static let extensions = Set(orderedExtensions)

    public static func isDocument(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    public static func isDocument(name: String) -> Bool {
        extensions.contains((name as NSString).pathExtension.lowercased())
    }
}

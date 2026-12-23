import Foundation

/// The files that both apps list and open as Markdown documents.
public enum MarkdownFileTypes {
    public static let extensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "markdn", "txt"]

    public static func isDocument(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }
}

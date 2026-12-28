import EditorKit

/// What a click on a page name or a hashtag does. The window that has the editor knows
/// the folder; it is not always the one in front, because a ⌘-click leaves it behind.
struct FolderLinkActions {
    let follow: (MarkdownWikilink) -> Void
    let search: (String) -> Void
    /// The pages that `[[` offers, and the text of one of them for its headings.
    var names: () async -> MarkdownWikilinkCompletion.Names? = { nil }
    var text: ([String]) async -> String? = { _ in nil }
}

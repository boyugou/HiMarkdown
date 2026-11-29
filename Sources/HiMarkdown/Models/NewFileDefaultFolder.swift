import Foundation

extension EditorPreferences {
    /// Filesystem path of the user-chosen folder where brand-new (untitled)
    /// documents are first saved and where untitled autosave writes. An empty
    /// string (the default) means "automatic": the app-managed Application
    /// Support autosave location, which keeps today's behavior unchanged.
    ///
    /// The path is the human-readable destination shown in Settings and the key
    /// under which the matching security-scoped bookmark is stored in
    /// `SecurityScopedBookmarkStore`. The path alone never grants sandbox
    /// access; the bookmark does. Resolving the folder for a write goes through
    /// `NewFileDefaultFolderResolver`, never raw `URL` access.
    static let newFileDefaultFolderPathKey = "hiMarkdownNewFileDefaultFolderPath"
    static let defaultNewFileDefaultFolderPath = ""

    /// The configured new-file folder path, or `nil` when unset/empty
    /// (automatic). A non-nil value is the standardized path of a directory the
    /// user picked; its access bookmark lives in `SecurityScopedBookmarkStore`.
    static func newFileDefaultFolderPath(in defaults: UserDefaults = .standard) -> String? {
        let raw = (defaults.string(forKey: newFileDefaultFolderPathKey) ?? defaultNewFileDefaultFolderPath)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? nil : raw
    }
}

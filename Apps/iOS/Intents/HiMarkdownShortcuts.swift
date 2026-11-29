import AppIntents

/// Surfaces the create/open intents as pre-built Siri phrases and Shortcuts
/// entries with no per-user setup. Every phrase includes `\(.applicationName)`
/// so it always names this app, never a source/destination app it interacted
/// with (this project's brand rule against naming other products).
struct HiMarkdownShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: CreateMarkdownDocumentIntent(),
            phrases: [
                "Create a note in \(.applicationName)",
                "New Markdown document in \(.applicationName)"
            ],
            shortTitle: "New Document",
            systemImageName: "doc.badge.plus"
        )
        AppShortcut(
            intent: OpenMarkdownDocumentIntent(),
            phrases: [
                "Open a note in \(.applicationName)",
                "Open a Markdown document in \(.applicationName)"
            ],
            shortTitle: "Open Document",
            systemImageName: "doc.text"
        )
        AppShortcut(
            intent: AppendToMarkdownDocumentIntent(),
            phrases: [
                "Append to a note in \(.applicationName)",
                "Add to a Markdown document in \(.applicationName)"
            ],
            shortTitle: "Append to Document",
            systemImageName: "text.append"
        )
    }
}

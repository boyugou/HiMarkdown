import Foundation

@MainActor
struct AppMenuToggleDefinition: Identifiable, Equatable {
    let id: String
    let title: String
    let helpText: String
    let accessibilityLabel: String
    let shortcut: AppCommandShortcut?

    var localizedHelpText: String {
        L(helpText)
    }

    var localizedAccessibilityLabel: String {
        L(accessibilityLabel)
    }
}

@MainActor
extension AppMenuToggleDefinition {
    static let outlineVisible = AppMenuToggleDefinition(
        id: "show-outline",
        title: "Show Outline",
        helpText: "Show or hide the document outline sidebar.",
        accessibilityLabel: "Show Outline",
        shortcut: AppCommandShortcut(key: "l", modifiers: [.command, .shift])
    )

    static let centerTextColumn = AppMenuToggleDefinition(
        id: "center-text-column",
        title: "Center Text Column",
        helpText: "Center the writing column in the editor window.",
        accessibilityLabel: "Center Text Column",
        shortcut: nil
    )

    static let fullWidthEditor = AppMenuToggleDefinition(
        id: "full-width-editor",
        title: "Full Width",
        helpText: "Use the full editor width while keeping comfortable page margins.",
        accessibilityLabel: "Full Width",
        shortcut: nil
    )

    static let statusBarVisible = AppMenuToggleDefinition(
        id: "show-status-bar",
        title: "Show Status Bar",
        helpText: "Show or hide the status bar (save state, word and character counts, reading time, and file path).",
        accessibilityLabel: "Show Status Bar",
        shortcut: nil
    )

    static let smartPunctuation = AppMenuToggleDefinition(
        id: "smart-punctuation",
        title: "Smart Punctuation",
        helpText: "Type curly quotes and en dashes automatically (skipped in code).",
        accessibilityLabel: "Smart Punctuation",
        shortcut: nil
    )

    static let viewToggles: [AppMenuToggleDefinition] = [
        .outlineVisible,
        .statusBarVisible,
        .smartPunctuation,
        .centerTextColumn,
        .fullWidthEditor,
    ]
}

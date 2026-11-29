import SwiftUI

@MainActor
extension AppCommandDefinition {
    static let selectionCommands: [AppCommandDefinition] = [
        .notification(
            id: "select-line",
            title: "Select Line",
            name: .selectHiMarkdownLine,
            shortcut: AppCommandShortcut(key: "l", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "select-word",
            title: "Select Word",
            name: .selectHiMarkdownWord,
            shortcut: AppCommandShortcut(key: "d", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "select-paragraph",
            title: "Select Paragraph",
            name: .selectHiMarkdownParagraph,
            availability: .editableEditor
        ),
        .notification(
            id: "duplicate-line",
            title: "Duplicate Line",
            name: .duplicateHiMarkdownLine,
            shortcut: AppCommandShortcut(key: "d", modifiers: [.command, .shift]),
            availability: .editableEditor
        ),
        .notification(
            id: "delete-line",
            title: "Delete Line",
            name: .deleteHiMarkdownLine,
            shortcut: AppCommandShortcut(key: "k", modifiers: [.command, .shift]),
            availability: .editableEditor,
            helpDescription: "Delete every line touched by the current selection."
        ),
        .notification(
            id: "move-line-up",
            title: "Move Line Up",
            name: .moveHiMarkdownLineUp,
            shortcut: AppCommandShortcut(key: "\u{F700}", modifiers: [.command, .option]),
            availability: .editableEditor,
            helpDescription: "Move the selected line block up."
        ),
        .notification(
            id: "move-line-down",
            title: "Move Line Down",
            name: .moveHiMarkdownLineDown,
            shortcut: AppCommandShortcut(key: "\u{F701}", modifiers: [.command, .option]),
            availability: .editableEditor,
            helpDescription: "Move the selected line block down."
        ),
        .notification(
            id: "sort-lines-ascending",
            title: "Sort Lines Ascending",
            name: .sortHiMarkdownLinesAscending,
            availability: .editableEditor,
            helpDescription: "Sort every line touched by the selection in case-insensitive alphabetical order."
        ),
        .notification(
            id: "sort-lines-descending",
            title: "Sort Lines Descending",
            name: .sortHiMarkdownLinesDescending,
            availability: .editableEditor,
            helpDescription: "Sort every line touched by the selection in reverse case-insensitive alphabetical order."
        ),
        .notification(
            id: "jump-to-previous-heading",
            title: "Previous Heading",
            name: .jumpToPreviousHiMarkdownHeading,
            shortcut: AppCommandShortcut(key: "\u{F700}", modifiers: [.command, .control]),
            availability: .editableEditor,
            helpDescription: "Move the caret to the closest heading before the current position."
        ),
        .notification(
            id: "jump-to-next-heading",
            title: "Next Heading",
            name: .jumpToNextHiMarkdownHeading,
            shortcut: AppCommandShortcut(key: "\u{F701}", modifiers: [.command, .control]),
            availability: .editableEditor,
            helpDescription: "Move the caret to the closest heading after the current position."
        ),
    ]

    static let textSelectionCommands: [AppCommandDefinition] = commands(
        withIDs: [
            "select-line",
            "select-word",
            "select-paragraph",
        ],
        from: selectionCommands
    )

    static let lineEditingCommands: [AppCommandDefinition] = commands(
        withIDs: [
            "duplicate-line",
            "delete-line",
            "move-line-up",
            "move-line-down",
            "sort-lines-ascending",
            "sort-lines-descending",
            "jump-to-previous-heading",
            "jump-to-next-heading",
        ],
        from: selectionCommands
    )
}

import SwiftUI

@MainActor
extension AppCommandDefinition {
    static let headingCommands: [AppCommandDefinition] = (0...6).map { level -> AppCommandDefinition in
        let isParagraph = level == 0
        let shortcut = isParagraph ? nil : AppCommandShortcut(key: "\(level)", modifiers: .command)
        return .heading(
            id: isParagraph ? "paragraph" : "heading-\(level)",
            title: isParagraph ? "Paragraph" : "Heading \(level)",
            level: level,
            shortcut: shortcut
        )
    } + [
        .notification(
            id: "increase-heading-level",
            title: "Increase Heading Level",
            name: .promoteHiMarkdownHeading,
            shortcut: AppCommandShortcut(key: "]", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .heading
        ),
        .notification(
            id: "decrease-heading-level",
            title: "Decrease Heading Level",
            name: .demoteHiMarkdownHeading,
            shortcut: AppCommandShortcut(key: "[", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .heading
        ),
    ]

    static let writingCommands: [AppCommandDefinition] = writingCommandDefinitions

    static let inlineFormattingCommands: [AppCommandDefinition] = commands(
        withIDs: [
            "bold",
            "italic",
            "underline",
            "strikethrough",
            "highlight",
            "code",
            "inline-math",
            "refresh-math-preview",
            "link",
            "wikilink",
            "open-link",
            "toggle-comment",
            "clear-formatting",
        ],
        from: writingCommands
    )

    static let blockFormattingCommands: [AppCommandDefinition] = commands(
        withIDs: [
            "blockquote",
            "bulleted-list",
            "numbered-list",
            "task-list",
            "toggle-task-checkbox",
            "increase-indent",
            "decrease-indent",
            "code-block",
            "math-block",
            "thematic-break",
        ],
        from: writingCommands
    )

    static let insertCommands: [AppCommandDefinition] = commands(
        withIDs: [
            "insert-table",
            "hard-line-break",
            "footnote",
            "image",
            "image-file",
        ],
        from: writingCommands
    )

    static func commands(
        withIDs ids: [String],
        from commands: [AppCommandDefinition]
    ) -> [AppCommandDefinition] {
        ids.compactMap { id in
            commands.first { $0.id == id }
        }
    }
}

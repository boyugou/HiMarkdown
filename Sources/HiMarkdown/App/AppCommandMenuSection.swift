import Foundation

@MainActor
struct AppCommandMenuSection: Identifiable {
    let id: String
    let commands: [AppCommandDefinition]
}

@MainActor
extension AppCommandMenuSection {
    static let paragraphFormatMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(id: "headings", commands: AppCommandDefinition.headingCommands),
        section(
            "lists",
            ["blockquote", "bulleted-list", "numbered-list", "task-list", "toggle-task-checkbox"],
            from: AppCommandDefinition.blockFormattingCommands
        ),
        section(
            "indentation",
            ["increase-indent", "decrease-indent"],
            from: AppCommandDefinition.blockFormattingCommands
        ),
        section(
            "blocks",
            ["code-block", "math-block", "thematic-break"],
            from: AppCommandDefinition.blockFormattingCommands
        ),
    ]

    static let inlineFormatMenu: [AppCommandMenuSection] = [
        section(
            "inline-style",
            ["bold", "italic", "underline", "strikethrough", "highlight"],
            from: AppCommandDefinition.inlineFormattingCommands
        ),
        section(
            "inline-code-math",
            ["code", "inline-math", "refresh-math-preview"],
            from: AppCommandDefinition.inlineFormattingCommands
        ),
        section("inline-links", ["link", "wikilink", "open-link"], from: AppCommandDefinition.inlineFormattingCommands),
        section(
            "inline-cleanup",
            ["toggle-comment", "clear-formatting"],
            from: AppCommandDefinition.inlineFormattingCommands
        ),
    ]

    static let insertFormatMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(
            id: "insert-structure",
            commands: AppCommandDefinition.commands(
                withIDs: ["insert-table"],
                from: AppCommandDefinition.insertCommands
            )
        ),
        AppCommandMenuSection(
            id: "insert-text",
            commands: AppCommandDefinition.commands(
                withIDs: ["hard-line-break", "footnote"],
                from: AppCommandDefinition.insertCommands
            )
        ),
        AppCommandMenuSection(
            id: "insert-media",
            commands: AppCommandDefinition.commands(
                withIDs: ["image", "image-file"],
                from: AppCommandDefinition.insertCommands
            )
        ),
    ]

    static let tableFormatMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(
            id: "table-rows",
            commands: AppCommandDefinition.commands(withIDs: [
                "table-insert-row-above",
                "table-insert-row-below",
                "table-move-row-up",
                "table-move-row-down",
            ], from: AppCommandDefinition.tableCommands)
        ),
        AppCommandMenuSection(
            id: "table-columns",
            commands: AppCommandDefinition.commands(withIDs: [
                "table-insert-column-left",
                "table-insert-column-right",
                "table-move-column-left",
                "table-move-column-right",
            ], from: AppCommandDefinition.tableCommands)
        ),
        AppCommandMenuSection(
            id: "table-align",
            commands: AppCommandDefinition.commands(withIDs: [
                "table-align-column-left",
                "table-align-column-center",
                "table-align-column-right",
                "table-clear-column-alignment",
            ], from: AppCommandDefinition.tableCommands)
        ),
        AppCommandMenuSection(
            id: "table-delete",
            commands: AppCommandDefinition.commands(withIDs: [
                "table-delete-row",
                "table-delete-column",
            ], from: AppCommandDefinition.tableCommands)
        ),
        AppCommandMenuSection(
            id: "table-format",
            commands: AppCommandDefinition.commands(withIDs: [
                "table-reflow",
                "table-sort-ascending",
                "table-sort-descending",
            ], from: AppCommandDefinition.tableCommands)
        ),
    ]

    static let exportMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(id: "export", commands: AppCommandDefinition.exportCommands),
    ]

    static let fileLocationMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(id: "file-location", commands: AppCommandDefinition.fileLocationCommands),
    ]

    static let textWidthMenu: [AppCommandMenuSection] = [
        AppCommandMenuSection(id: "text-width", commands: AppCommandDefinition.layoutCommands),
    ]

    private static func section(
        _ id: String,
        _ commandIDs: [String],
        from commands: [AppCommandDefinition]
    ) -> AppCommandMenuSection {
        AppCommandMenuSection(id: id, commands: AppCommandDefinition.commands(withIDs: commandIDs, from: commands))
    }
}

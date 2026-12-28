import SwiftUI

@MainActor
extension AppCommandDefinition {
    static let writingCommandDefinitions: [AppCommandDefinition] = [
        .notification(
            id: "insert-table",
            title: "Insert Table",
            name: .insertHiMarkdownTable,
            shortcut: AppCommandShortcut(key: "t", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .table
        ),
        .notification(
            id: "code",
            title: "Code",
            name: .applyHiMarkdownCode,
            shortcut: AppCommandShortcut(key: "c", modifiers: [.command, .control]),
            availability: .inlineFormatting,
            format: .inlineCode
        ),
        .notification(
            id: "code-block",
            title: "Code Block",
            name: .applyHiMarkdownCodeBlock,
            shortcut: AppCommandShortcut(key: "c", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .codeBlock
        ),
        .notification(
            id: "inline-math",
            title: "Inline Math",
            name: .applyHiMarkdownInlineMath,
            // Command-M minimizes a window and Option-Command-M all of them.
            shortcut: AppCommandShortcut(key: "m", modifiers: [.command, .control]),
            availability: .inlineFormatting,
            format: .inlineMath
        ),
        .notification(
            id: "math-block",
            title: "Math Block",
            name: .applyHiMarkdownMathBlock,
            shortcut: AppCommandShortcut(key: "m", modifiers: [.command, .shift]),
            availability: .editableEditor,
            format: .mathBlock
        ),
        .notification(
            id: "refresh-math-preview",
            title: "Refresh Math Preview",
            name: .refreshHiMarkdownRenderedPreviews,
            availability: .editableEditor
        ),
        .notification(
            id: "thematic-break",
            title: "Thematic Break",
            name: .applyHiMarkdownThematicBreak,
            shortcut: AppCommandShortcut(key: "-", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .thematicBreak
        ),
        .notification(
            id: "hard-line-break",
            title: "Hard Line Break",
            name: .applyHiMarkdownHardLineBreak,
            shortcut: AppCommandShortcut(key: "return", modifiers: .shift),
            availability: .editableEditor
        ),
        .notification(
            id: "footnote",
            title: "Footnote",
            name: .applyHiMarkdownFootnote,
            availability: .editableEditor,
            format: .footnote
        ),
        .notification(
            id: "blockquote",
            title: "Blockquote",
            name: .applyHiMarkdownBlockquote,
            shortcut: AppCommandShortcut(key: "'", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .quote
        ),
        .notification(
            id: "bulleted-list",
            title: "Bulleted List",
            name: .applyHiMarkdownUnorderedList,
            shortcut: AppCommandShortcut(key: "u", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .list
        ),
        .notification(
            id: "numbered-list",
            title: "Numbered List",
            name: .applyHiMarkdownOrderedList,
            shortcut: AppCommandShortcut(key: "o", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .list
        ),
        .notification(
            id: "task-list",
            title: "Task List",
            name: .applyHiMarkdownTaskList,
            shortcut: AppCommandShortcut(key: "l", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .list
        ),
        .notification(
            id: "toggle-task-checkbox",
            title: "Toggle Task Checkbox",
            name: .toggleHiMarkdownTaskCheckbox,
            shortcut: AppCommandShortcut(key: "u", modifiers: [.command, .shift]),
            availability: .taskContext
        ),
        .notification(
            id: "increase-indent",
            title: "Increase Indent",
            name: .increaseHiMarkdownIndent,
            shortcut: AppCommandShortcut(key: "]", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "decrease-indent",
            title: "Decrease Indent",
            name: .decreaseHiMarkdownIndent,
            shortcut: AppCommandShortcut(key: "[", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "link",
            title: "Link",
            name: .applyHiMarkdownLink,
            shortcut: AppCommandShortcut(key: "k", modifiers: .command),
            availability: .editableEditor,
            format: .link
        ),
        .notification(
            id: "wikilink",
            title: "Wikilink",
            name: .applyHiMarkdownWikilink,
            availability: .editableEditor,
            format: .link
        ),
        .notification(
            id: "open-link",
            title: "Open Link",
            name: .openHiMarkdownLink,
            shortcut: AppCommandShortcut(key: "return", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "image",
            title: "Image",
            name: .applyHiMarkdownImage,
            shortcut: AppCommandShortcut(key: "i", modifiers: [.command, .shift]),
            availability: .editableEditor,
            format: .image
        ),
        .notification(
            id: "image-file",
            title: "Image from File",
            name: .insertHiMarkdownImageFile,
            shortcut: AppCommandShortcut(key: "i", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .image
        ),
        .notification(
            id: "bold",
            title: "Bold",
            name: .applyHiMarkdownStrong,
            shortcut: AppCommandShortcut(key: "b", modifiers: .command),
            availability: .inlineFormatting,
            format: .bold
        ),
        .notification(
            id: "italic",
            title: "Italic",
            name: .applyHiMarkdownEmphasis,
            shortcut: AppCommandShortcut(key: "i", modifiers: .command),
            availability: .inlineFormatting,
            format: .italic
        ),
        .notification(
            id: "underline",
            title: "Underline",
            name: .applyHiMarkdownUnderline,
            shortcut: AppCommandShortcut(key: "u", modifiers: .command),
            availability: .inlineFormatting,
            format: .underline
        ),
        .notification(
            id: "strikethrough",
            title: "Strikethrough",
            name: .applyHiMarkdownStrikethrough,
            shortcut: AppCommandShortcut(key: "x", modifiers: [.command, .shift]),
            availability: .inlineFormatting,
            format: .strikethrough
        ),
        .notification(
            id: "highlight",
            title: "Highlight",
            name: .applyHiMarkdownHighlight,
            shortcut: AppCommandShortcut(key: "h", modifiers: [.command, .shift]),
            availability: .inlineFormatting,
            format: .highlight
        ),
        .notification(
            id: "clear-formatting",
            title: "Clear Formatting",
            name: .clearHiMarkdownFormatting,
            shortcut: AppCommandShortcut(key: "\\", modifiers: .command),
            availability: .editableEditor
        ),
        .notification(
            id: "toggle-comment",
            title: "Toggle Comment",
            name: .applyHiMarkdownHTMLComment,
            shortcut: AppCommandShortcut(key: "/", modifiers: [.command, .option]),
            availability: .editableEditor,
            format: .comment
        ),
    ]

    /// Toggle commands for the alert callouts. Each carries its kind's raw
    /// value as the notification payload and shares one notification name.
    static let alertCommands: [AppCommandDefinition] = [
        (raw: "note", title: "Note"),
        (raw: "tip", title: "Tip"),
        (raw: "important", title: "Important"),
        (raw: "warning", title: "Warning"),
        (raw: "caution", title: "Caution"),
    ].map { entry in
        AppCommandDefinition.notification(
            id: "alert-\(entry.raw)",
            title: "\(entry.title) Callout",
            name: .applyHiMarkdownAlert,
            payload: entry.raw,
            availability: .editableEditor,
            format: .quote
        )
    }
}

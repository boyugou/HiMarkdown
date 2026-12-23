import SwiftUI

@MainActor
extension AppCommandDefinition {
    static let documentCommands: [AppCommandDefinition] = [
        .notification(
            id: "new-document",
            title: "New Document",
            name: .newHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "n", modifiers: .command)
        ),
        .notification(
            id: "new-tab",
            title: "New Tab",
            name: .newHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "t", modifiers: .command),
            helpDescription: "Open a new untitled Markdown document tab."
        ),
        .notification(
            id: "new-window",
            title: "New Window",
            name: .newHiMarkdownWindow,
            shortcut: AppCommandShortcut(key: "n", modifiers: [.command, .option]),
            helpDescription: "Open another window."
        ),
        .notification(
            id: "open",
            title: "Open…",
            name: .openHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "o", modifiers: .command)
        ),
        .notification(
            id: "open-in-new-window",
            title: "Open in New Window",
            name: .openHiMarkdownDocumentInNewWindow,
            availability: .multipleDocuments,
            helpDescription: "Move this document to a window of its own."
        ),
        .notification(
            id: "close-document",
            title: "Close",
            name: .closeHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "w", modifiers: .command),
            availability: .keyWindow,
            helpDescription: "Close the document, or the window when it has none."
        ),
        .notification(
            id: "close-window",
            title: "Close Window",
            name: .closeHiMarkdownWindow,
            shortcut: AppCommandShortcut(key: "w", modifiers: [.command, .shift]),
            availability: .keyWindow,
            helpDescription: "Close the window with all its documents."
        ),
        .notification(
            id: "reopen-closed-document",
            title: "Reopen Closed File",
            name: .reopenClosedHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "t", modifiers: [.command, .shift]),
            availability: .recentlyClosedDocument,
            helpDescription: "Reopen the most recently closed Markdown file tab."
        ),
        .notification(
            id: "open-folder",
            title: "Open Folder…",
            name: .openHiMarkdownFolder,
            shortcut: AppCommandShortcut(key: "o", modifiers: [.command, .shift]),
            helpDescription: "Browse a folder's Markdown files in the sidebar."
        ),
        .notification(
            id: "open-quickly",
            title: "Open Quickly…",
            name: .showHiMarkdownQuickOpen,
            shortcut: AppCommandShortcut(key: "p", modifiers: [.command, .shift]),
            availability: .workspaceFolder,
            helpDescription: "Fuzzy-find a file in the open workspace folder."
        ),
        .notification(
            id: "save",
            title: "Save",
            name: .saveHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "s", modifiers: .command),
            availability: .openDocument
        ),
        .notification(
            id: "save-as",
            title: "Save As…",
            name: .saveHiMarkdownDocumentAs,
            shortcut: AppCommandShortcut(key: "s", modifiers: [.command, .shift]),
            availability: .openDocument,
            helpDescription: "Save this document to a new Markdown file."
        ),
        .notification(
            id: "save-all",
            title: "Save All",
            name: .saveAllHiMarkdownDocuments,
            shortcut: AppCommandShortcut(key: "s", modifiers: [.command, .option]),
            availability: .saveableDocuments
        ),
        .notification(
            id: "duplicate-document",
            title: "Duplicate",
            name: .duplicateHiMarkdownDocument,
            availability: .documentFile,
            helpDescription: "Open an unsaved copy of this document."
        ),
        .notification(
            id: "rename-document",
            title: "Rename…",
            name: .renameHiMarkdownDocument,
            availability: .documentFile,
            helpDescription: "Give the file of this document another name."
        ),
        .notification(
            id: "move-document",
            title: "Move To…",
            name: .moveHiMarkdownDocument,
            availability: .documentFile,
            helpDescription: "Move the file of this document to another folder."
        ),
        .notification(
            id: "revert-to-saved",
            title: "Revert to Saved",
            name: .revertHiMarkdownDocument,
            availability: .revertableDocument,
            helpDescription: "Discard local edits and restore the last saved document state."
        ),
        .notification(
            id: "reopen-with-encoding",
            title: "Reopen with Encoding…",
            name: .reopenHiMarkdownWithEncoding,
            availability: .documentFile,
            helpDescription: "Re-read the current file's bytes using a chosen text encoding."
        ),
        .notification(
            id: "print",
            title: "Print…",
            name: .printHiMarkdownDocument,
            shortcut: AppCommandShortcut(key: "p", modifiers: .command),
            availability: .openDocument
        ),
    ]

    static let documentCreationCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "new-document",
        "new-tab",
        "new-window",
        "open",
    ])

    static let documentReopeningCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "open-in-new-window",
        "reopen-closed-document",
    ])

    static let documentClosingCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "close-document",
        "close-window",
    ])

    static let workspaceOpeningCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "open-folder",
        "open-quickly",
    ])

    static let documentSavingCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "save",
        "save-as",
        "save-all",
    ])

    static let documentFileCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "duplicate-document",
        "rename-document",
        "move-document",
    ])

    static let documentRecoveryCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "revert-to-saved",
        "reopen-with-encoding",
    ])

    static let documentPrintCommands: [AppCommandDefinition] = documentCommands(withIDs: [
        "print",
    ])

    private static func documentCommands(withIDs ids: [String]) -> [AppCommandDefinition] {
        commands(withIDs: ids, from: documentCommands)
    }

    /// ⌘⇧[ / ⌘⇧] move to the previous / next open document tab, wrapping
    /// around. Per-tab number shortcuts are deliberately omitted: ⌘1–⌘6 are
    /// the heading-level commands.
    static let tabNavigationCommands: [AppCommandDefinition] = [
        .notification(
            id: "previous-tab",
            title: "Previous Tab",
            name: .switchToPreviousHiMarkdownTab,
            shortcut: AppCommandShortcut(key: "[", modifiers: [.command, .shift]),
            availability: .multipleDocuments
        ),
        .notification(
            id: "next-tab",
            title: "Next Tab",
            name: .switchToNextHiMarkdownTab,
            shortcut: AppCommandShortcut(key: "]", modifiers: [.command, .shift]),
            availability: .multipleDocuments
        ),
    ]

    static let exportCommands: [AppCommandDefinition] = [
        .notification(
            id: "export-html",
            title: "Export as HTML…",
            name: .exportHiMarkdownAsHTML,
            availability: .openDocument
        ),
        .notification(
            id: "export-html-no-styles",
            title: "Export as HTML (No Styles)…",
            name: .exportHiMarkdownAsHTMLNoStyles,
            availability: .openDocument
        ),
        .notification(
            id: "export-pdf",
            title: "Export as PDF…",
            name: .exportHiMarkdownAsPDF,
            availability: .openDocument
        ),
        .notification(
            id: "export-rtf",
            title: "Export as RTF…",
            name: .exportHiMarkdownAsRTF,
            availability: .openDocument
        ),
        .notification(
            id: "export-docx",
            title: "Export as Word (.docx)…",
            name: .exportHiMarkdownAsDOCX,
            availability: .openDocument
        ),
        .notification(
            id: "export-image",
            title: "Export as Image (.png)…",
            name: .exportHiMarkdownAsPNG,
            availability: .openDocument
        ),
        .notification(
            id: "export-epub",
            title: "Export as EPUB…",
            name: .exportHiMarkdownAsEPUB,
            availability: .openDocument
        ),
    ]

    static let viewCommands: [AppCommandDefinition] = [
        .notification(
            id: "show-document-statistics",
            title: "Show Document Statistics",
            name: .showHiMarkdownDocumentStatistics,
            availability: .editableEditor
        ),
        .notification(
            id: "go-to-line",
            title: "Go to Line…",
            name: .goToHiMarkdownLine,
            shortcut: AppCommandShortcut(key: "g", modifiers: [.command, .option]),
            availability: .editableEditor
        ),
        .responderAction(
            id: "jump-to-selection",
            title: "Jump to Selection",
            selectorName: "centerSelectionInVisibleArea:",
            shortcut: AppCommandShortcut(key: "j", modifiers: .command)
        ),
        .notification(
            id: "zoom-in",
            title: "Zoom In",
            name: .zoomInHiMarkdownEditor,
            shortcut: AppCommandShortcut(key: "=", modifiers: .command)
        ),
        .notification(
            id: "zoom-out",
            title: "Zoom Out",
            name: .zoomOutHiMarkdownEditor,
            shortcut: AppCommandShortcut(key: "-", modifiers: .command)
        ),
        .notification(
            id: "actual-size",
            title: "Actual Size",
            name: .resetHiMarkdownEditorZoom,
            shortcut: AppCommandShortcut(key: "0", modifiers: .command)
        ),
    ]

    static let layoutCommands: [AppCommandDefinition] = [
        .notification(
            id: "narrow-text-column",
            title: "Narrow Text Column",
            name: .narrowHiMarkdownEditorColumn,
            shortcut: AppCommandShortcut(key: "-", modifiers: [.command, .option, .shift])
        ),
        .notification(
            id: "widen-text-column",
            title: "Widen Text Column",
            name: .widenHiMarkdownEditorColumn,
            shortcut: AppCommandShortcut(key: "=", modifiers: [.command, .option, .shift])
        ),
        .notification(
            id: "reset-text-column-width",
            title: "Reset Text Column Width",
            name: .resetHiMarkdownEditorColumn,
            shortcut: AppCommandShortcut(key: "0", modifiers: [.command, .option, .shift])
        ),
    ]

    static let pasteboardCommands: [AppCommandDefinition] = [
        .notification(
            id: "copy-plain-text",
            title: "Copy as Plain Text",
            name: .copyHiMarkdownAsPlainText,
            shortcut: AppCommandShortcut(key: "c", modifiers: [.command, .shift]),
            availability: .editableEditor
        ),
        .notification(
            id: "copy-html",
            title: "Copy as HTML",
            name: .copyHiMarkdownAsHTML,
            availability: .editableEditor
        ),
        .notification(
            id: "copy-html-code",
            title: "Copy as HTML Code",
            name: .copyHiMarkdownAsHTMLCode,
            availability: .editableEditor,
            helpDescription: "Copy the selection's rendered HTML markup as plain text, for pasting into a code editor or CMS."
        ),
        .notification(
            id: "copy-code-block",
            title: "Copy Code Block",
            name: .copyHiMarkdownCodeBlock,
            availability: .codeBlockContext,
            helpDescription: "Copy the content of the fenced code block at the caret, excluding the ``` fences."
        ),
        .notification(
            id: "paste-plain-text",
            title: "Paste as Plain Text",
            name: .pasteHiMarkdownAsPlainText,
            shortcut: AppCommandShortcut(key: "v", modifiers: [.command, .shift]),
            availability: .editableEditor
        ),
    ]

    static let fileLocationCommands: [AppCommandDefinition] = [
        .notification(
            id: "copy-file-path",
            title: "Copy File Path",
            name: .copyHiMarkdownFilePath,
            shortcut: AppCommandShortcut(key: "c", modifiers: [.command, .option, .shift]),
            availability: .documentFile,
            helpDescription: "Copy the current Markdown file's full path."
        ),
        .notification(
            id: "reveal-in-finder",
            title: "Reveal in Finder",
            name: .revealHiMarkdownFileInFinder,
            availability: .documentFile,
            helpDescription: "Show the current Markdown file in Finder."
        ),
        .notification(
            id: "share-document",
            title: "Share…",
            name: .shareHiMarkdownDocument,
            availability: .documentFile,
            helpDescription: "Share the current Markdown file with other apps."
        ),
    ]
}

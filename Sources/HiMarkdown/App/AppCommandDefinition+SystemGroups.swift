import AppKit
import SwiftUI

@MainActor
extension AppCommandDefinition {
    static let findCommands: [AppCommandDefinition] = [
        .textFinder(
            id: "find",
            title: "Find…",
            action: .showFindInterface,
            shortcut: AppCommandShortcut(key: "f", modifiers: .command)
        ),
        .textFinder(
            id: "find-next",
            title: "Find Next",
            action: .nextMatch,
            shortcut: AppCommandShortcut(key: "g", modifiers: .command)
        ),
        .textFinder(
            id: "find-previous",
            title: "Find Previous",
            action: .previousMatch,
            shortcut: AppCommandShortcut(key: "g", modifiers: [.command, .shift])
        ),
        .textFinder(
            id: "use-selection-for-find",
            title: "Use Selection for Find",
            action: .setSearchString,
            shortcut: AppCommandShortcut(key: "e", modifiers: .command)
        ),
        .textFinder(
            id: "replace",
            title: "Replace…",
            action: .showReplaceInterface,
            shortcut: AppCommandShortcut(key: "f", modifiers: [.command, .option])
        ),
        .textFinder(id: "replace-once", title: "Replace", action: .replace),
        .textFinder(id: "replace-and-find", title: "Replace and Find", action: .replaceAndFind),
        .textFinder(id: "replace-all", title: "Replace All", action: .replaceAll),
        .textFinder(
            id: "replace-all-in-selection",
            title: "Replace All in Selection",
            action: .replaceAllInSelection
        ),
        .textFinder(id: "select-all-matches", title: "Select All Matches", action: .selectAll),
        .textFinder(
            id: "select-all-matches-in-selection",
            title: "Select All Matches in Selection",
            action: .selectAllInSelection
        ),
    ]

    /// Beside the commands for one document in Edit > Find.
    static let folderFindCommands: [AppCommandDefinition] = [
        .notification(
            id: "find-in-folder",
            title: "Find in Folder…",
            name: .showHiMarkdownFindInFolder,
            shortcut: AppCommandShortcut(key: "f", modifiers: [.command, .shift]),
            availability: .workspaceFolder,
            helpDescription: "Search the contents of files in the open workspace folder."
        ),
    ]

    static let textSystemCommands: [AppCommandDefinition] = [
        .responderAction(
            id: "show-spelling-and-grammar",
            title: "Show Spelling and Grammar",
            selectorName: "showGuessPanel:",
            shortcut: AppCommandShortcut(key: ":", modifiers: .command)
        ),
        .responderAction(
            id: "check-document-now",
            title: "Check Document Now",
            selectorName: "checkSpelling:",
            shortcut: AppCommandShortcut(key: ";", modifiers: .command)
        ),
        .behaviorMode(
            id: "check-spelling-while-typing",
            title: "Check Spelling While Typing",
            target: .textChecking(.checkSpelling),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "check-grammar-with-spelling",
            title: "Check Grammar With Spelling",
            target: .textChecking(.checkGrammar),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "correct-spelling-automatically",
            title: "Correct Spelling Automatically",
            target: .textChecking(.correctSpelling),
            availability: .editableEditor
        ),
    ]

    static let textTransformationCommands: [AppCommandDefinition] = [
        .responderAction(
            id: "make-upper-case",
            title: "Make Upper Case",
            selectorName: "uppercaseWord:"
        ),
        .responderAction(
            id: "make-lower-case",
            title: "Make Lower Case",
            selectorName: "lowercaseWord:"
        ),
        .responderAction(
            id: "capitalize",
            title: "Capitalize",
            selectorName: "capitalizeWord:"
        ),
    ]

    static let textSubstitutionCommands: [AppCommandDefinition] = [
        .responderAction(
            id: "show-substitutions",
            title: "Show Substitutions",
            selectorName: "orderFrontSubstitutionsPanel:"
        ),
        .behaviorMode(
            id: "smart-copy-paste",
            title: "Smart Copy/Paste",
            target: .textChecking(.smartCopyPaste),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "smart-quotes",
            title: "Smart Quotes",
            target: .textChecking(.smartQuotes),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "smart-dashes",
            title: "Smart Dashes",
            target: .textChecking(.smartDashes),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "smart-links",
            title: "Smart Links",
            target: .textChecking(.smartLinks),
            availability: .editableEditor
        ),
        .behaviorMode(
            id: "text-replacement",
            title: "Text Replacement",
            target: .textChecking(.textReplacement),
            availability: .editableEditor
        ),
    ]

    static let modeCommands: [AppCommandDefinition] = [
        .behaviorMode(
            id: "source-code-mode",
            title: "Source Code Mode",
            target: .sourceCodeMode,
            // ⌘/ shown here for the menu, but actually toggled by an app-level
            // key monitor (see AppDelegate): SwiftUI renders this accelerator
            // yet never fires it on current macOS. The monitor consumes the
            // event before menu dispatch, so there is no double toggle.
            shortcut: AppCommandShortcut(key: "/", modifiers: .command)
        ),
        .behaviorMode(
            id: "focus-mode",
            title: "Focus Mode",
            target: .focusMode,
            // Not Control-Command-F: that is the system's Full Screen.
            shortcut: AppCommandShortcut(key: "o", modifiers: [.command, .control])
        ),
        .behaviorMode(
            id: "typewriter-mode",
            title: "Typewriter Mode",
            target: .typewriterMode,
            shortcut: AppCommandShortcut(key: "t", modifiers: [.command, .control])
        ),
        .behaviorMode(
            id: "active-line-highlight",
            title: "Highlight Active Line",
            target: .activeLineHighlight
        ),
    ]

    static let codeBlockPresentationCommands: [AppCommandDefinition] = [
        .behaviorMode(
            id: "show-code-block-line-numbers",
            title: "Show Code Block Line Numbers",
            target: .codeBlockLineNumbers
        ),
        .behaviorMode(
            id: "wrap-code-block-lines",
            title: "Wrap Code Block Lines",
            target: .codeBlockLineWrapping
        ),
    ]

    static let allCommands: [AppCommandDefinition] =
        documentCommands +
        exportCommands +
        viewCommands +
        pasteboardCommands +
        fileLocationCommands +
        selectionCommands +
        headingCommands +
        writingCommands +
        tableCommands +
        findCommands +
        folderFindCommands +
        textSystemCommands +
        textSubstitutionCommands +
        textTransformationCommands +
        modeCommands +
        codeBlockPresentationCommands +
        layoutCommands +
        tabNavigationCommands +
        alertCommands
}

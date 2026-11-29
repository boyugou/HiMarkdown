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
        .responderAction(
            id: "check-spelling-while-typing",
            title: "Check Spelling While Typing",
            selectorName: "toggleContinuousSpellChecking:"
        ),
        .responderAction(
            id: "check-grammar-with-spelling",
            title: "Check Grammar With Spelling",
            selectorName: "toggleGrammarChecking:"
        ),
        .responderAction(
            id: "correct-spelling-automatically",
            title: "Correct Spelling Automatically",
            selectorName: "toggleAutomaticSpellingCorrection:"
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
        .responderAction(
            id: "smart-copy-paste",
            title: "Smart Copy/Paste",
            selectorName: "toggleSmartInsertDelete:"
        ),
        .responderAction(
            id: "smart-quotes",
            title: "Smart Quotes",
            selectorName: "toggleAutomaticQuoteSubstitution:"
        ),
        .responderAction(
            id: "smart-dashes",
            title: "Smart Dashes",
            selectorName: "toggleAutomaticDashSubstitution:"
        ),
        .responderAction(
            id: "smart-links",
            title: "Smart Links",
            selectorName: "toggleAutomaticLinkDetection:"
        ),
        .responderAction(
            id: "text-replacement",
            title: "Text Replacement",
            selectorName: "toggleAutomaticTextReplacement:"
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
            shortcut: AppCommandShortcut(key: "\u{F70B}", modifiers: [])
        ),
        .behaviorMode(
            id: "typewriter-mode",
            title: "Typewriter Mode",
            target: .typewriterMode,
            shortcut: AppCommandShortcut(key: "\u{F70C}", modifiers: [])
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
        textSystemCommands +
        textSubstitutionCommands +
        textTransformationCommands +
        modeCommands +
        codeBlockPresentationCommands +
        layoutCommands +
        tabNavigationCommands +
        alertCommands
}

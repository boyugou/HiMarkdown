import AppKit
import PlatformKit
import SwiftUI

struct HiMarkdownCommands: Commands {
    @ObservedObject var recentDocuments = RecentDocumentsMenuModel.shared
    @AppStorage(EditorPreferences.outlineVisibleKey) private var outlineVisible = EditorPreferences.defaultOutlineVisible
    @AppStorage(EditorPreferences.statusBarVisibleKey) private var statusBarVisible = EditorPreferences.defaultStatusBarVisible
    @AppStorage(EditorPreferences.sourceCodeModeKey) private var sourceCodeMode = EditorPreferences.defaultSourceCodeMode
    @AppStorage(EditorPreferences.focusModeKey) private var focusMode = EditorPreferences.defaultFocusMode
    @AppStorage(EditorPreferences.typewriterModeKey) private var typewriterMode = EditorPreferences.defaultTypewriterMode
    @AppStorage(EditorPreferences.activeLineHighlightKey) private var activeLineHighlight = EditorPreferences.defaultActiveLineHighlight
    @AppStorage(EditorPreferences.centerEditorKey) private var centerEditor = EditorPreferences.defaultCenterEditor
    @AppStorage(EditorPreferences.fullWidthEditorKey) private var fullWidthEditor = EditorPreferences.defaultFullWidthEditor
    @AppStorage(EditorPreferences.codeBlockLineNumbersKey) private var codeBlockLineNumbers = EditorPreferences.defaultCodeBlockLineNumbers
    @AppStorage(EditorPreferences.codeBlockLineWrappingKey) private var codeBlockLineWrapping = EditorPreferences.defaultCodeBlockLineWrapping
    @AppStorage(ThemeStore.selectedIDKey) var selectedThemeID = ""
    @AppStorage(ThemeStore.autoByAppearanceKey) var autoThemeByAppearance = false
    @AppStorage(EditorPreferences.smartPunctuationKey) private var smartPunctuation = EditorPreferences.defaultSmartPunctuation
    @FocusedValue(\.hiMarkdownWorkspaceFolderAvailable) var workspaceFolderAvailable
    @FocusedValue(\.hiMarkdownEditorFocus) var editorFocus
    @FocusedValue(\.hiMarkdownDocumentOpen) var documentOpen
    /// Observed solely to rebuild the Theme menu when user themes change.
    @AppStorage(ThemeStore.userThemesRevisionKey) var userThemesRevision = 0
    @FocusedValue(\.hiMarkdownTableContextAvailable) var tableContextAvailable
    @FocusedValue(\.hiMarkdownTaskContextAvailable) var taskContextAvailable
    @FocusedValue(\.hiMarkdownCodeBlockContextAvailable) var codeBlockContextAvailable
    @FocusedValue(\.hiMarkdownDocumentFileAvailable) var documentFileAvailable
    @FocusedValue(\.hiMarkdownRecentlyClosedDocumentAvailable) var recentlyClosedDocumentAvailable
    @FocusedValue(\.hiMarkdownCloseableDocumentAvailable) var closeableDocumentAvailable
    @FocusedValue(\.hiMarkdownRevertableDocumentAvailable) var revertableDocumentAvailable
    @FocusedValue(\.hiMarkdownSaveableDocumentsAvailable) var saveableDocumentsAvailable
    @FocusedValue(\.hiMarkdownMultipleDocumentsAvailable) var multipleDocumentsAvailable
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            fileCreationAndOpeningItems
        }

        CommandGroup(replacing: .saveItem) {
            fileSavingAndRecoveryItems
        }

        CommandGroup(replacing: .printItem) {
            filePrintItems
        }

        CommandGroup(after: .saveItem) {
            fileLocationMenu
        }

        CommandGroup(replacing: .importExport) {
            exportMenu
        }

        CommandGroup(after: .toolbar) {
            preferenceToggle(AppMenuToggleDefinition.outlineVisible, isOn: $outlineVisible)

            preferenceToggle(AppMenuToggleDefinition.statusBarVisible, isOn: $statusBarVisible)

            preferenceToggle(AppMenuToggleDefinition.smartPunctuation, isOn: $smartPunctuation)

            preferenceToggle(AppMenuToggleDefinition.centerTextColumn, isOn: $centerEditor)

            preferenceToggle(AppMenuToggleDefinition.fullWidthEditor, isOn: $fullWidthEditor)

            textWidthMenu

            codeBlockPresentationMenu

            Divider()

            modeMenu

            Divider()

            ForEach(AppCommandDefinition.viewCommands) { command in
                commandButton(command)
            }
        }

        CommandGroup(after: .pasteboard) {
            ForEach(AppCommandDefinition.pasteboardCommands) { command in
                commandButton(command)
            }

            Divider()

            Menu(L("Selection")) {
                ForEach(AppCommandDefinition.textSelectionCommands) { command in
                    commandButton(command)
                }
            }

            Menu(L("Lines")) {
                ForEach(AppCommandDefinition.lineEditingCommands) { command in
                    commandButton(command)
                }
            }
        }

        CommandGroup(after: .textEditing) {
            ForEach(AppCommandDefinition.findCommands) { command in
                commandButton(command)
            }

            Divider()

            textEditingToolsMenu
        }

        topLevelMenus

        CommandGroup(after: .help) {
            if let policy = MarkdownLinks.privacyPolicy {
                Link(L("Privacy Policy"), destination: policy)
            }

            Button(L("Acknowledgements…")) {
                openWindow(id: "acknowledgements")
            }
        }
    }

    /// The app's own top-level menus plus the Window-menu tab navigation,
    /// grouped into one `Commands` value so `body` stays within the
    /// `CommandsBuilder` arity. Kept here (not in `+Menus.swift`) so the
    /// command shell still references each top-level menu directly.
    @CommandsBuilder
    private var topLevelMenus: some Commands {
        CommandGroup(after: .windowList) {
            ForEach(AppCommandDefinition.tabNavigationCommands) { command in
                commandButton(command)
            }
        }

        paragraphMenu
        formatMenu
        themeMenu
    }

    @ViewBuilder
    func modeCommandToggle(_ command: AppCommandDefinition) -> some View {
        if let target = command.behaviorPreferenceTarget {
            if let shortcut = command.shortcut {
                Toggle(L(command.title), isOn: modeBinding(for: target))
                    .keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.modifiers)
                    .help(command.helpText)
                    .accessibilityLabel(command.accessibilityLabel)
            } else {
                Toggle(L(command.title), isOn: modeBinding(for: target))
                    .help(command.helpText)
                    .accessibilityLabel(command.accessibilityLabel)
            }
        } else {
            commandButton(command)
        }
    }

    private func modeBinding(for target: EditorBehaviorPreferenceToggle.Target) -> Binding<Bool> {
        switch target {
        case .sourceCodeMode:
            return $sourceCodeMode
        case .typewriterMode:
            return $typewriterMode
        case .focusMode:
            return $focusMode
        case .activeLineHighlight:
            return $activeLineHighlight
        case .codeBlockLineNumbers:
            return $codeBlockLineNumbers
        case .codeBlockLineWrapping:
            return $codeBlockLineWrapping
        }
    }
}

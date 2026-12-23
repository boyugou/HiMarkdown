import SwiftUI

struct HiMarkdownCommands: Commands {
    @ObservedObject var recentDocuments = RecentDocumentsMenuModel.shared
    @ObservedObject var keyWindow = KeyWindowModel.shared
    @AppStorage(EditorPreferences.outlineVisibleKey)
    private var outlineVisible = EditorPreferences.defaultOutlineVisible
    @AppStorage(EditorPreferences.statusBarVisibleKey)
    private var statusBarVisible = EditorPreferences.defaultStatusBarVisible
    @AppStorage(EditorPreferences.centerEditorKey)
    private var centerEditor = EditorPreferences.defaultCenterEditor
    @AppStorage(EditorPreferences.fullWidthEditorKey)
    private var fullWidthEditor = EditorPreferences.defaultFullWidthEditor
    @AppStorage(ThemeStore.selectedIDKey)
    var selectedThemeID = ""
    @AppStorage(ThemeStore.autoByAppearanceKey)
    var autoThemeByAppearance = false
    @AppStorage(EditorPreferences.smartPunctuationKey)
    var smartPunctuation = EditorPreferences.defaultSmartPunctuation
    @FocusedValue(\.hiMarkdownWorkspaceFolderAvailable) var workspaceFolderAvailable
    @FocusedValue(\.hiMarkdownEditorFocus) var editorFocus
    @FocusedValue(\.hiMarkdownDocumentOpen) var documentOpen
    /// Observed solely to rebuild the Theme menu when user themes change.
    @AppStorage(ThemeStore.userThemesRevisionKey)
    var userThemesRevision = 0
    @FocusedValue(\.hiMarkdownTableContextAvailable) var tableContextAvailable
    @FocusedValue(\.hiMarkdownTaskContextAvailable) var taskContextAvailable
    @FocusedValue(\.hiMarkdownCodeBlockContextAvailable) var codeBlockContextAvailable
    @FocusedValue(\.hiMarkdownFormatAvailability) var formatAvailability
    @FocusedValue(\.hiMarkdownDocumentFileAvailable) var documentFileAvailable
    @FocusedValue(\.hiMarkdownRecentlyClosedDocumentAvailable) var recentlyClosedDocumentAvailable
    @FocusedValue(\.hiMarkdownRevertableDocumentAvailable) var revertableDocumentAvailable
    @FocusedValue(\.hiMarkdownSaveableDocumentsAvailable) var saveableDocumentsAvailable
    @FocusedValue(\.hiMarkdownMultipleDocumentsAvailable) var multipleDocumentsAvailable
    @Environment(\.openWindow) var openWindow

    var body: some Commands {
        // The menus stay when the last window is gone, so they provide the way
        // to open one.
        let _ = DocumentWindows.shared.openWindow = { [openWindow] id in
            openWindow(id: HiMarkdownApp.documentWindowGroup, value: id)
        }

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
            findMenu

            textEditingToolsMenu
        }

        topLevelMenus

        CommandGroup(after: .help) {
            helpMenuItems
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

        // Show and Hide Sidebar, with Control-Command-S.
        SidebarCommands()

        paragraphMenu
        formatMenu
        themeMenu
    }
}

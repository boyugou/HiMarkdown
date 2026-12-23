import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class AppCommandDefinitionTests: XCTestCase {
    /// The menus are SwiftUI commands, which a test cannot open, so this reads
    /// which groups their code uses. A command outside them has no menu item.
    func testEveryCommandHasAMenuItem() throws {
        let groups: [String: [AppCommandDefinition]] = [
            "alertCommands": AppCommandDefinition.alertCommands,
            "blockFormattingCommands": AppCommandDefinition.blockFormattingCommands,
            "codeBlockPresentationCommands": AppCommandDefinition.codeBlockPresentationCommands,
            "documentClosingCommands": AppCommandDefinition.documentClosingCommands,
            "documentCreationCommands": AppCommandDefinition.documentCreationCommands,
            "documentPrintCommands": AppCommandDefinition.documentPrintCommands,
            "documentRecoveryCommands": AppCommandDefinition.documentRecoveryCommands,
            "documentReopeningCommands": AppCommandDefinition.documentReopeningCommands,
            "documentSavingCommands": AppCommandDefinition.documentSavingCommands,
            "documentFileCommands": AppCommandDefinition.documentFileCommands,
            "exportCommands": AppCommandDefinition.exportCommands,
            "fileLocationCommands": AppCommandDefinition.fileLocationCommands,
            "findCommands": AppCommandDefinition.findCommands,
            "folderFindCommands": AppCommandDefinition.folderFindCommands,
            "headingCommands": AppCommandDefinition.headingCommands,
            "inlineFormattingCommands": AppCommandDefinition.inlineFormattingCommands,
            "insertCommands": AppCommandDefinition.insertCommands,
            "layoutCommands": AppCommandDefinition.layoutCommands,
            "lineEditingCommands": AppCommandDefinition.lineEditingCommands,
            "modeCommands": AppCommandDefinition.modeCommands,
            "pasteboardCommands": AppCommandDefinition.pasteboardCommands,
            "tabNavigationCommands": AppCommandDefinition.tabNavigationCommands,
            "tableCommands": AppCommandDefinition.tableCommands,
            "textSelectionCommands": AppCommandDefinition.textSelectionCommands,
            "textSubstitutionCommands": AppCommandDefinition.textSubstitutionCommands,
            "textSystemCommands": AppCommandDefinition.textSystemCommands,
            "textTransformationCommands": AppCommandDefinition.textTransformationCommands,
            "viewCommands": AppCommandDefinition.viewCommands,
            "workspaceOpeningCommands": AppCommandDefinition.workspaceOpeningCommands
        ]
        let app = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Sources/HiMarkdown/App")
        let menus = try FileManager.default.contentsOfDirectory(at: app, includingPropertiesForKeys: nil)
            .filter { file in
                ["HiMarkdownCommands", "AppCommandMenuSection"].contains { file.lastPathComponent.hasPrefix($0) }
            }
            .map { try String(contentsOf: $0, encoding: .utf8) }
            .joined()
        let shown = Set(groups.filter { menus.contains("AppCommandDefinition.\($0.key)") }.values.joined().map(\.id))
        XCTAssertEqual(AppCommandDefinition.allCommands.map(\.id).filter { !shown.contains($0) }, [])
    }

    func testDocumentCommandsExposeExpectedNativeShortcuts() {
        XCTAssertEqual(
            AppCommandDefinition.documentCommands.map(\.title),
            [
                "New Document",
                "New Tab",
                "New Window",
                "Open…",
                "Open in New Window",
                "Close",
                "Close Window",
                "Reopen Closed File",
                "Open Folder…",
                "Open Quickly…",
                "Save",
                "Save As…",
                "Save All",
                "Duplicate",
                "Rename…",
                "Move To…",
                "Revert to Saved",
                "Reopen with Encoding…",
                "Print…"
            ]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentCommands.compactMap(\.shortcut?.description),
            [
                "command+n",
                "command+t",
                "command+option+n",
                "command+o",
                "command+w",
                "command+shift+w",
                "command+shift+t",
                "command+shift+o",
                "command+shift+p",
                "command+s",
                "command+shift+s",
                "command+option+s",
                "command+p"
            ]
        )
    }

    func testNewTabCommandCreatesUntitledDocumentTab() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "new-tab" }

        XCTAssertEqual(command?.title, "New Tab")
        XCTAssertEqual(command?.notificationName, .newHiMarkdownDocument)
        XCTAssertEqual(command?.shortcut?.description, "command+t")
        XCTAssertEqual(command?.helpText, "Open a new untitled Markdown document tab. (⌘T)")
    }

    func testShortcutDisplayDescriptionUsesNativeMacGlyphs() {
        XCTAssertEqual(
            AppCommandShortcut(key: "s", modifiers: [.command, .shift]).displayDescription,
            "⇧⌘S"
        )
        XCTAssertEqual(
            AppCommandShortcut(key: "c", modifiers: [.command, .option, .shift]).displayDescription,
            "⌥⇧⌘C"
        )
        XCTAssertEqual(
            AppCommandShortcut(key: "return", modifiers: [.shift]).displayDescription,
            "⇧↩"
        )
        XCTAssertEqual(
            AppCommandShortcut(key: "\u{F700}", modifiers: [.command, .option]).displayDescription,
            "⌥⌘↑"
        )
    }

    func testPrintCommandPostsNativeDocumentPrintNotification() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "print" }

        XCTAssertEqual(command?.title, "Print…")
        XCTAssertEqual(command?.notificationName, .printHiMarkdownDocument)
        XCTAssertEqual(command?.availability, .openDocument)
    }

    func testSaveAllCommandPostsNativeDocumentSaveAllNotification() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "save-all" }

        XCTAssertEqual(command?.title, "Save All")
        XCTAssertEqual(command?.notificationName, .saveAllHiMarkdownDocuments)
        XCTAssertEqual(command?.shortcut?.description, "command+option+s")
        XCTAssertEqual(command?.helpText, "Save every open Markdown document. (⌥⌘S)")
    }

    func testSaveAllCommandRequiresSaveableOpenDocuments() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "save-all" }

        XCTAssertEqual(command?.availability, .saveableDocuments)
        XCTAssertFalse(command?.isEnabled(workspaceFolderAvailable: false, saveableDocumentsAvailable: false) == true)
        XCTAssertTrue(command?.isEnabled(workspaceFolderAvailable: false, saveableDocumentsAvailable: true) == true)
    }

    func testSingleDocumentSaveCommandsStayAvailableWhileATableCellHasFocus() {
        let commands = AppCommandDefinition.documentSavingCommands.filter { ["save", "save-as"].contains($0.id) }

        XCTAssertEqual(commands.map(\.id), ["save", "save-as"])
        XCTAssertTrue(commands.allSatisfy { $0.availability == .openDocument })
        XCTAssertTrue(commands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: true, editableEditorAvailable: false)
        })
        XCTAssertTrue(commands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false, documentOpen: true)
        })
    }

    /// Settings and Acknowledgements have no document, and Close works there too.
    func testCloseCommandsNeedOnlyAWindow() {
        let commands = AppCommandDefinition.documentClosingCommands
        XCTAssertEqual(commands.map(\.notificationName), [.closeHiMarkdownDocument, .closeHiMarkdownWindow])
        for command in commands {
            XCTAssertTrue(command.isEnabled(workspaceFolderAvailable: false, keyWindowAvailable: true))
            XCTAssertFalse(command.isEnabled(
                workspaceFolderAvailable: true, documentOpen: true, documentFileAvailable: true,
                keyWindowAvailable: false
            ))
        }
    }

    func testReopenClosedCommandRestoresMostRecentFileTab() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "reopen-closed-document" }

        XCTAssertEqual(command?.title, "Reopen Closed File")
        XCTAssertEqual(command?.notificationName, .reopenClosedHiMarkdownDocument)
        XCTAssertEqual(command?.shortcut?.description, "command+shift+t")
        XCTAssertEqual(command?.helpText, "Reopen the most recently closed Markdown file tab. (⇧⌘T)")
    }

    func testReopenClosedCommandRequiresRecentlyClosedFile() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "reopen-closed-document" }

        XCTAssertEqual(command?.availability, .recentlyClosedDocument)
        XCTAssertFalse(command?.isEnabled(
            workspaceFolderAvailable: true,
            tableContextAvailable: true,
            documentFileAvailable: true,
            recentlyClosedDocumentAvailable: false
        ) == true)
        XCTAssertTrue(command?.isEnabled(
            workspaceFolderAvailable: false,
            tableContextAvailable: false,
            documentFileAvailable: false,
            recentlyClosedDocumentAvailable: true
        ) == true)
    }

    func testDocumentCommandsAreSplitIntoNativeFileMenuGroups() {
        XCTAssertEqual(
            AppCommandDefinition.documentCreationCommands.map(\.id),
            ["new-document", "new-tab", "new-window", "open"]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentClosingCommands.map(\.id),
            ["close-document", "close-window"]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentReopeningCommands.map(\.id),
            ["open-in-new-window", "reopen-closed-document"]
        )
        XCTAssertEqual(
            AppCommandDefinition.workspaceOpeningCommands.map(\.id),
            ["open-folder", "open-quickly"]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentSavingCommands.map(\.id),
            ["save", "save-as", "save-all"]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentRecoveryCommands.map(\.id),
            ["revert-to-saved", "reopen-with-encoding"]
        )
        XCTAssertEqual(
            AppCommandDefinition.documentPrintCommands.map(\.id),
            ["print"]
        )
    }

    func testWorkspaceScopedCommandsRequireAnOpenWorkspaceFolder() {
        let commands = AppCommandDefinition.documentCommands + AppCommandDefinition.folderFindCommands
        let commandsByID = Dictionary(uniqueKeysWithValues: commands.map { ($0.id, $0) })

        XCTAssertEqual(commandsByID["open-folder"]?.availability, .always)
        XCTAssertEqual(commandsByID["open-quickly"]?.availability, .workspaceFolder)
        XCTAssertEqual(commandsByID["find-in-folder"]?.availability, .workspaceFolder)

        XCTAssertTrue(commandsByID["open-folder"]?.isEnabled(workspaceFolderAvailable: false) == true)
        XCTAssertFalse(commandsByID["open-quickly"]?.isEnabled(workspaceFolderAvailable: false) == true)
        XCTAssertFalse(commandsByID["find-in-folder"]?.isEnabled(workspaceFolderAvailable: false) == true)
        XCTAssertTrue(commandsByID["open-quickly"]?.isEnabled(workspaceFolderAvailable: true) == true)
        XCTAssertTrue(commandsByID["find-in-folder"]?.isEnabled(workspaceFolderAvailable: true) == true)
    }

    func testTableCommandsRequireTableContext() {
        XCTAssertFalse(AppCommandDefinition.tableCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.tableCommands.allSatisfy { $0.availability == .tableContext })
        XCTAssertTrue(AppCommandDefinition.tableCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: true, tableContextAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.tableCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, tableContextAvailable: true)
        })
    }

    func testToggleTaskCheckboxRequiresTaskContext() {
        let command = AppCommandDefinition.blockFormattingCommands.first { $0.id == "toggle-task-checkbox" }

        XCTAssertEqual(command?.availability, .taskContext)
        XCTAssertFalse(command?.isEnabled(
            workspaceFolderAvailable: true,
            editableEditorAvailable: true,
            taskContextAvailable: false
        ) == true)
        XCTAssertTrue(command?.isEnabled(
            workspaceFolderAvailable: false,
            editableEditorAvailable: false,
            taskContextAvailable: true
        ) == true)
    }

    func testEditorMutatingCommandsRequireEditableEditorContext() {
        let mutatingCommands =
            AppCommandDefinition.headingCommands +
            AppCommandDefinition.writingCommands.filter { $0.id != "toggle-task-checkbox" } +
            AppCommandDefinition.selectionCommands +
            AppCommandDefinition.alertCommands

        XCTAssertFalse(mutatingCommands.isEmpty)
        let cellCommands = mutatingCommands.filter {
            $0.isEnabled(workspaceFolderAvailable: false, tableCellEditorAvailable: true)
        }
        XCTAssertEqual(
            Set(cellCommands.map(\.id)),
            ["bold", "italic", "underline", "strikethrough", "highlight", "code", "inline-math"]
        )
        XCTAssertTrue(mutatingCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: true, editableEditorAvailable: false)
        })
        XCTAssertTrue(mutatingCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }

    func testViewCommandsExposeDocumentStatisticsAndNavigation() {
        XCTAssertEqual(
            AppCommandDefinition.viewCommands.map(\.title),
            [
                "Show Document Statistics",
                "Go to Line…",
                "Jump to Selection",
                "Zoom In",
                "Zoom Out",
                "Actual Size",
            ]
        )
        XCTAssertEqual(
            AppCommandDefinition.viewCommands.map(\.notificationName),
            [
                .showHiMarkdownDocumentStatistics,
                .goToHiMarkdownLine,
                nil,
                .zoomInHiMarkdownEditor,
                .zoomOutHiMarkdownEditor,
                .resetHiMarkdownEditorZoom,
            ]
        )
    }

    func testEditingCommandsRequireEditableEditorContext() {
        let contentCommands =
            AppCommandDefinition.pasteboardCommands.filter { $0.id != "copy-code-block" } +
            AppCommandDefinition.viewCommands.filter { ["show-document-statistics", "go-to-line"].contains($0.id) }

        XCTAssertFalse(contentCommands.isEmpty)
        XCTAssertTrue(contentCommands.allSatisfy { $0.availability == .editableEditor })
        XCTAssertTrue(contentCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: true, editableEditorAvailable: false)
        })
        XCTAssertTrue(contentCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true)
        })
    }

    func testViewCommandsExposeNativeZoomShortcuts() {
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.viewCommands.map { ($0.id, $0) })

        XCTAssertEqual(commandsByID["go-to-line"]?.shortcut?.description, "command+option+g")
        XCTAssertEqual(commandsByID["jump-to-selection"]?.shortcut?.description, "command+j")
        XCTAssertEqual(commandsByID["zoom-in"]?.shortcut?.description, "command+=")
        XCTAssertEqual(commandsByID["zoom-out"]?.shortcut?.description, "command+-")
        XCTAssertEqual(commandsByID["actual-size"]?.shortcut?.description, "command+0")
    }

    /// `perform()` is the single, app-scoped command site, so it owns the
    /// global font-size mutation. No editor window observes the zoom
    /// notification anymore, so if `perform()` stopped applying it zoom would
    /// silently break (and, applied per window instead, would multiply).
    func testZoomCommandPerformAppliesFontSizeMutationOnceAtCommandSite() {
        let defaults = UserDefaults.standard
        let key = EditorPreferences.fontSizeKey
        let saved = defaults.object(forKey: key)
        defer {
            if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        defaults.set(16.0, forKey: key)

        let zoomIn = AppCommandDefinition.viewCommands.first { $0.id == "zoom-in" }
        zoomIn?.perform(center: NotificationCenter())

        XCTAssertEqual(defaults.double(forKey: key), 17)
    }

    func testViewPreferenceTogglesExposePolishedMenuMetadata() {
        XCTAssertEqual(
            AppMenuToggleDefinition.viewToggles.map(\.title),
            ["Show Outline", "Show Status Bar", "Center Text Column", "Full Width"]
        )

        let togglesByID = Dictionary(uniqueKeysWithValues: AppMenuToggleDefinition.viewToggles.map { ($0.id, $0) })
        XCTAssertEqual(togglesByID["show-outline"]?.helpText, "Show or hide the document outline sidebar.")
        XCTAssertEqual(togglesByID["show-outline"]?.shortcut?.description, "command+shift+l")
        XCTAssertNil(togglesByID["show-status-bar"]?.shortcut)
        XCTAssertEqual(togglesByID["center-text-column"]?.helpText, "Center the writing column in the editor window.")
        XCTAssertNil(togglesByID["center-text-column"]?.shortcut)
        XCTAssertEqual(
            togglesByID["full-width-editor"]?.helpText,
            "Use the full editor width while keeping comfortable page margins."
        )
        XCTAssertNil(togglesByID["full-width-editor"]?.shortcut)
    }

    func testLayoutCommandsExposeNativeColumnWidthControls() {
        XCTAssertEqual(
            AppCommandDefinition.layoutCommands.map(\.title),
            ["Narrow Text Column", "Widen Text Column", "Reset Text Column Width"]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.layoutCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["narrow-text-column"]?.notificationName, .narrowHiMarkdownEditorColumn)
        XCTAssertEqual(commandsByID["narrow-text-column"]?.shortcut?.description, "command+option+shift+-")
        XCTAssertEqual(commandsByID["widen-text-column"]?.notificationName, .widenHiMarkdownEditorColumn)
        XCTAssertEqual(commandsByID["widen-text-column"]?.shortcut?.description, "command+option+shift+=")
        XCTAssertEqual(commandsByID["reset-text-column-width"]?.notificationName, .resetHiMarkdownEditorColumn)
        XCTAssertEqual(commandsByID["reset-text-column-width"]?.shortcut?.description, "command+option+shift+0")
    }

    func testAllCommandsIncludesLayoutCommandsForAuditing() {
        let allCommandIDs = Set(AppCommandDefinition.allCommands.map(\.id))

        XCTAssertTrue(AppCommandDefinition.layoutCommands.allSatisfy { allCommandIDs.contains($0.id) })
    }

    func testViewCommandsExposeNativeJumpToSelectionAction() {
        let command = AppCommandDefinition.viewCommands.first { $0.id == "jump-to-selection" }

        XCTAssertEqual(command?.title, "Jump to Selection")
        XCTAssertEqual(command?.kind, .responderAction)
        XCTAssertEqual(command?.responderActionSelectorName, "centerSelectionInVisibleArea:")
        XCTAssertEqual(command?.availability, .editableEditor)
        XCTAssertFalse(command?.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: false) == true)
        XCTAssertTrue(command?.isEnabled(workspaceFolderAvailable: false, editableEditorAvailable: true) == true)
    }

    func testFileLocationCommandsExposeFilePathCommand() {
        let command = AppCommandDefinition.fileLocationCommands.first { $0.id == "copy-file-path" }

        XCTAssertEqual(command?.title, "Copy File Path")
        XCTAssertEqual(command?.notificationName, .copyHiMarkdownFilePath)
        XCTAssertEqual(command?.shortcut?.description, "command+option+shift+c")
    }

    func testFileLocationCommandsExposeRevealInFinderCommand() {
        let command = AppCommandDefinition.fileLocationCommands.first { $0.id == "reveal-in-finder" }

        XCTAssertEqual(command?.title, "Reveal in Finder")
        XCTAssertEqual(command?.notificationName, .revealHiMarkdownFileInFinder)
        XCTAssertNil(command?.shortcut)
    }

    func testFileLocationCommandsExposeShareCommand() {
        let command = AppCommandDefinition.fileLocationCommands.first { $0.id == "share-document" }

        XCTAssertEqual(command?.title, "Share…")
        XCTAssertEqual(command?.notificationName, .shareHiMarkdownDocument)
        XCTAssertEqual(command?.availability, .documentFile)
        XCTAssertNil(command?.shortcut)
    }

    func testFileLocationCommandsRequireSavedDocumentURL() {
        XCTAssertFalse(AppCommandDefinition.fileLocationCommands.isEmpty)
        XCTAssertTrue(AppCommandDefinition.fileLocationCommands.allSatisfy { $0.availability == .documentFile })
        XCTAssertTrue(AppCommandDefinition.fileLocationCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: true, tableContextAvailable: true, documentFileAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.fileLocationCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, tableContextAvailable: false, documentFileAvailable: true)
        })
    }

    func testReopenWithEncodingRequiresSavedDocumentURL() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "reopen-with-encoding" }

        XCTAssertEqual(command?.availability, .documentFile)
        XCTAssertFalse(command?.isEnabled(workspaceFolderAvailable: true, documentFileAvailable: false) == true)
        XCTAssertTrue(command?.isEnabled(workspaceFolderAvailable: false, documentFileAvailable: true) == true)
    }

    func testRevertToSavedRequiresRevertableDocument() {
        let command = AppCommandDefinition.documentCommands.first { $0.id == "revert-to-saved" }

        XCTAssertEqual(command?.availability, .revertableDocument)
        XCTAssertFalse(command?.isEnabled(
            workspaceFolderAvailable: true,
            tableContextAvailable: true,
            documentFileAvailable: true,
            recentlyClosedDocumentAvailable: true,
            keyWindowAvailable: true,
            revertableDocumentAvailable: false
        ) == true)
        XCTAssertTrue(command?.isEnabled(
            workspaceFolderAvailable: false,
            tableContextAvailable: false,
            documentFileAvailable: false,
            recentlyClosedDocumentAvailable: false,
            keyWindowAvailable: false,
            revertableDocumentAvailable: true
        ) == true)
    }

    func testPasteboardCommandsOnlyExposeClipboardActions() {
        XCTAssertEqual(
            AppCommandDefinition.pasteboardCommands.map(\.title),
            ["Copy as Plain Text", "Copy as HTML", "Copy as HTML Code", "Copy Code Block", "Paste as Plain Text"]
        )
    }

    func testCopyCodeBlockRequiresCodeBlockContext() {
        let command = AppCommandDefinition.pasteboardCommands.first { $0.id == "copy-code-block" }

        XCTAssertEqual(command?.availability, .codeBlockContext)
        XCTAssertFalse(command?.isEnabled(
            workspaceFolderAvailable: true,
            editableEditorAvailable: true,
            codeBlockContextAvailable: false
        ) == true)
        XCTAssertTrue(command?.isEnabled(
            workspaceFolderAvailable: false,
            editableEditorAvailable: false,
            codeBlockContextAvailable: true
        ) == true)
    }

    func testCopyAsHTMLCodeCommandIsDistinctFromCopyAsHTML() {
        let code = AppCommandDefinition.pasteboardCommands.first { $0.id == "copy-html-code" }
        XCTAssertEqual(code?.title, "Copy as HTML Code")
        XCTAssertEqual(code?.notificationName, .copyHiMarkdownAsHTMLCode)
        XCTAssertNil(code?.shortcut)
        // Distinct from the formatted-paste "Copy as HTML".
        XCTAssertNotEqual(code?.notificationName, .copyHiMarkdownAsHTML)
    }

    func testPasteboardCommandsExposeCopyAsHTMLCommand() {
        let command = AppCommandDefinition.pasteboardCommands.first { $0.id == "copy-html" }

        XCTAssertEqual(command?.title, "Copy as HTML")
        XCTAssertEqual(command?.notificationName, .copyHiMarkdownAsHTML)
        XCTAssertNil(command?.shortcut)
    }

    func testFileLocationCommandsStayOutOfPasteboardActions() {
        XCTAssertEqual(
            AppCommandDefinition.fileLocationCommands.map(\.title),
            ["Copy File Path", "Reveal in Finder", "Share…"]
        )
    }

    func testSelectionCommandsAreSeparatedFromPasteboardActions() {
        XCTAssertEqual(
            AppCommandDefinition.selectionCommands.map(\.title),
            [
                "Select Line",
                "Select Word",
                "Select Paragraph",
                "Duplicate Line",
                "Delete Line",
                "Move Line Up",
                "Move Line Down",
                "Sort Lines Ascending",
                "Sort Lines Descending",
                "Previous Heading",
                "Next Heading",
            ]
        )
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.selectionCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["select-line"]?.shortcut?.description, "command+l")
        XCTAssertEqual(commandsByID["select-word"]?.shortcut?.description, "command+d")
        XCTAssertEqual(commandsByID["select-paragraph"]?.notificationName, .selectHiMarkdownParagraph)
        XCTAssertNil(commandsByID["select-paragraph"]?.shortcut)
        XCTAssertEqual(commandsByID["duplicate-line"]?.shortcut?.description, "command+shift+d")
        XCTAssertEqual(commandsByID["delete-line"]?.shortcut?.description, "command+shift+k")
        XCTAssertEqual(commandsByID["delete-line"]?.notificationName, .deleteHiMarkdownLine)
        XCTAssertEqual(commandsByID["move-line-up"]?.shortcut?.description, "command+option+up")
        XCTAssertEqual(commandsByID["move-line-up"]?.notificationName, .moveHiMarkdownLineUp)
        XCTAssertEqual(commandsByID["move-line-down"]?.shortcut?.description, "command+option+down")
        XCTAssertEqual(commandsByID["move-line-down"]?.notificationName, .moveHiMarkdownLineDown)
    }

    func testEditMenuSelectionCommandsAreGroupedForPolishedMenus() {
        XCTAssertEqual(
            AppCommandDefinition.textSelectionCommands.map(\.title),
            ["Select Line", "Select Word", "Select Paragraph"]
        )
        XCTAssertEqual(
            AppCommandDefinition.lineEditingCommands.map(\.title),
            ["Duplicate Line", "Delete Line", "Move Line Up", "Move Line Down",
             "Sort Lines Ascending", "Sort Lines Descending",
             "Previous Heading", "Next Heading"]
        )
        XCTAssertEqual(
            (AppCommandDefinition.textSelectionCommands + AppCommandDefinition.lineEditingCommands).map(\.id),
            AppCommandDefinition.selectionCommands.map(\.id)
        )
    }

    func testWritingCommandsCoverToolbarFormattingCommands() {
        let menuTitles = Set(AppCommandDefinition.writingCommands.map(\.title))
        let toolbarTitles = Set(EditorFormattingCommand.toolbarCommands.map(\.title))

        XCTAssertTrue(toolbarTitles.isSubset(of: menuTitles))
    }

    func testWritingCommandsAreCoveredByFormatSubmenus() {
        let writingCommandIDs = Set(AppCommandDefinition.writingCommands.map(\.id))
        let submenuCommandIDs = Set(
            (
                AppCommandDefinition.inlineFormattingCommands
                    + AppCommandDefinition.blockFormattingCommands
                    + AppCommandDefinition.insertCommands
            ).map(\.id)
        )

        XCTAssertEqual(submenuCommandIDs, writingCommandIDs)
    }

    func testFormatSubmenusExposePolishedWritingGroups() {
        XCTAssertEqual(
            AppCommandDefinition.blockFormattingCommands.map(\.title),
            [
                "Blockquote",
                "Bulleted List",
                "Numbered List",
                "Task List",
                "Toggle Task Checkbox",
                "Increase Indent",
                "Decrease Indent",
                "Code Block",
                "Math Block",
                "Thematic Break",
            ]
        )
        XCTAssertEqual(
            AppCommandDefinition.inlineFormattingCommands.map(\.title),
            [
                "Bold",
                "Italic",
                "Underline",
                "Strikethrough",
                "Highlight",
                "Code",
                "Inline Math",
                "Refresh Math Preview",
                "Link",
                "Wikilink",
                "Open Link",
                "Toggle Comment",
                "Clear Formatting"
            ]
        )
        XCTAssertEqual(
            AppCommandDefinition.insertCommands.map(\.title),
            ["Insert Table", "Hard Line Break", "Footnote", "Image", "Image from File"]
        )
    }

    func testFormatMenuSectionsKeepWritingMenusStructured() {
        XCTAssertEqual(
            AppCommandMenuSection.paragraphFormatMenu.map(\.id),
            ["headings", "lists", "indentation", "blocks"]
        )
        XCTAssertEqual(
            AppCommandMenuSection.paragraphFormatMenu.flatMap(\.commands).map(\.id),
            (AppCommandDefinition.headingCommands + AppCommandDefinition.blockFormattingCommands).map(\.id)
        )
        XCTAssertEqual(
            AppCommandMenuSection.paragraphFormatMenu.map { $0.commands.map(\.title) },
            [
                [
                    "Paragraph",
                    "Heading 1",
                    "Heading 2",
                    "Heading 3",
                    "Heading 4",
                    "Heading 5",
                    "Heading 6",
                    "Increase Heading Level",
                    "Decrease Heading Level"
                ],
                ["Blockquote", "Bulleted List", "Numbered List", "Task List", "Toggle Task Checkbox"],
                ["Increase Indent", "Decrease Indent"],
                ["Code Block", "Math Block", "Thematic Break"],
            ],
            "Paragraph should separate headings, list shapes, indentation, and block inserts instead of mixing nine block-level actions in one group"
        )
        XCTAssertEqual(
            AppCommandMenuSection.inlineFormatMenu.flatMap(\.commands).map(\.id),
            AppCommandDefinition.inlineFormattingCommands.map(\.id)
        )
        XCTAssertEqual(
            AppCommandMenuSection.inlineFormatMenu.map { $0.commands.map(\.title) },
            [
                ["Bold", "Italic", "Underline", "Strikethrough", "Highlight"],
                ["Code", "Inline Math", "Refresh Math Preview"],
                ["Link", "Wikilink", "Open Link"],
                ["Toggle Comment", "Clear Formatting"],
            ],
            "Format > Inline Style should group styling, code/math, links, and cleanup actions instead of presenting one long undifferentiated list"
        )
        XCTAssertEqual(
            AppCommandMenuSection.insertFormatMenu.flatMap(\.commands).map(\.id),
            AppCommandDefinition.insertCommands.map(\.id)
        )
        XCTAssertEqual(
            AppCommandMenuSection.insertFormatMenu.map { $0.commands.map(\.title) },
            [
                ["Insert Table"],
                ["Hard Line Break", "Footnote"],
                ["Image", "Image from File"],
            ],
            "Format > Insert should separate structural inserts, text marks, and media actions instead of mixing them in one flat list"
        )
    }

    func testTableMenuSectionsSeparateRowsColumnsAndDeletion() {
        XCTAssertEqual(
            AppCommandMenuSection.tableFormatMenu.map(\.id),
            ["table-rows", "table-columns", "table-align", "table-delete", "table-format"]
        )
        XCTAssertEqual(
            AppCommandMenuSection.tableFormatMenu.map { $0.commands.map(\.title) },
            [
                ["Insert Row Above", "Insert Row Below", "Move Row Up", "Move Row Down"],
                ["Insert Column Left", "Insert Column Right", "Move Column Left", "Move Column Right"],
                ["Align Column Left", "Align Column Center", "Align Column Right", "Clear Column Alignment"],
                ["Delete Row", "Delete Column"],
                ["Format Table", "Sort Column Ascending", "Sort Column Descending"],
            ]
        )
        XCTAssertEqual(
            AppCommandMenuSection.tableFormatMenu.flatMap(\.commands).map(\.id),
            AppCommandDefinition.tableCommands.map(\.id)
        )
    }

    func testInsertCommandsExposeFootnoteMenuAction() {
        let command = AppCommandDefinition.insertCommands.first { $0.id == "footnote" }

        XCTAssertEqual(command?.title, "Footnote")
        XCTAssertEqual(command?.notificationName, .applyHiMarkdownFootnote)
        XCTAssertNil(command?.shortcut)
    }

    func testInsertCommandsExposeHardLineBreakMenuAction() {
        let command = AppCommandDefinition.insertCommands.first { $0.id == "hard-line-break" }

        XCTAssertEqual(command?.title, "Hard Line Break")
        XCTAssertEqual(command?.notificationName, .applyHiMarkdownHardLineBreak)
        XCTAssertEqual(command?.shortcut?.description, "shift+return")
    }

    func testInlineCommandsExposeOpenLinkMenuAction() {
        let command = AppCommandDefinition.inlineFormattingCommands.first { $0.id == "open-link" }

        XCTAssertEqual(command?.title, "Open Link")
        XCTAssertEqual(command?.notificationName, .openHiMarkdownLink)
        XCTAssertEqual(command?.shortcut?.description, "command+return")
        XCTAssertEqual(command?.helpText, "Open the Markdown link at the insertion point. (⌘↩)")
    }

    func testIndentCommandsExposeNativeMenuShortcuts() {
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.blockFormattingCommands.map { (
            $0.id,
            $0
        ) })

        XCTAssertEqual(commandsByID["increase-indent"]?.notificationName, .increaseHiMarkdownIndent)
        XCTAssertEqual(commandsByID["increase-indent"]?.shortcut?.description, "command+]")
        XCTAssertEqual(commandsByID["decrease-indent"]?.notificationName, .decreaseHiMarkdownIndent)
        XCTAssertEqual(commandsByID["decrease-indent"]?.shortcut?.description, "command+[")
    }

    func testHeadingLevelCommandsExposeMenuShortcuts() {
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.headingCommands.map { ($0.id, $0) })

        XCTAssertEqual(commandsByID["increase-heading-level"]?.notificationName, .promoteHiMarkdownHeading)
        XCTAssertEqual(commandsByID["increase-heading-level"]?.shortcut?.description, "command+option+]")
        XCTAssertEqual(commandsByID["decrease-heading-level"]?.notificationName, .demoteHiMarkdownHeading)
        XCTAssertEqual(commandsByID["decrease-heading-level"]?.shortcut?.description, "command+option+[")
    }

    func testAllCommandsIncludesTableMenuCommandsForAuditing() {
        let allCommandIDs = Set(AppCommandDefinition.allCommands.map(\.id))

        XCTAssertTrue(AppCommandDefinition.tableCommands.allSatisfy { allCommandIDs.contains($0.id) })
    }

    func testCommandShortcutsAreUniqueWithinKnownCommands() {
        let shortcuts = AppCommandDefinition.allCommands.compactMap(\.shortcut?.description)

        XCTAssertEqual(shortcuts.count, Set(shortcuts).count)
    }

    func testCommandShortcutsDoNotConflictWithViewToggles() {
        let commandShortcuts = AppCommandDefinition.allCommands.compactMap(\.shortcut?.description)
        let toggleShortcuts = AppMenuToggleDefinition.viewToggles.compactMap(\.shortcut?.description)
        let allMenuShortcuts = commandShortcuts + toggleShortcuts

        XCTAssertEqual(allMenuShortcuts.count, Set(allMenuShortcuts).count)
    }

    func testMenuShortcutsAvoidReservedMacSystemShortcuts() {
        let reservedShortcuts: Set<String> = [
            "command+shift+/", // Help
            "command+`", // the next window
            "command+shift+`",
            "command+m", // Minimize and Minimize All
            "command+option+m",
            "command+h", // Hide and Hide Others
            "command+option+h",
            "command+q",
            "command+shift+q", // Log Out
            "command+control+q", // Lock Screen
            "command+control+f", // Full Screen
            "command+control+s", // Show or Hide Sidebar
            "command+control+d", // Look Up
            "command+option+d", // the Dock
            "command+,",
            "command+shift+3", // pictures of the screen
            "command+shift+4",
            "command+shift+5",
        ]
        let commandShortcuts = AppCommandDefinition.allCommands.compactMap(\.shortcut?.description)
        let toggleShortcuts = AppMenuToggleDefinition.viewToggles.compactMap(\.shortcut?.description)
        let reservedInUse = (commandShortcuts + toggleShortcuts).filter { reservedShortcuts.contains($0) }

        XCTAssertTrue(
            reservedInUse.isEmpty,
            "Do not steal macOS-reserved menu shortcuts such as ⌘? / Help search: \(reservedInUse.joined(separator: ", "))"
        )
    }

    /// On a MacBook the function keys change the brightness and the volume.
    func testShortcutsNeedNoFunctionKey() {
        let functionKeys: ClosedRange<UInt32> = 0xF704...0xF726
        for command in AppCommandDefinition.allCommands {
            guard let key = command.shortcut?.key.unicodeScalars.first else { continue }
            XCTAssertFalse(functionKeys.contains(key.value), command.id)
        }
    }

    func testMenuCommandTitlesUseNativeEllipsisGlyph() {
        let commandTitles = AppCommandDefinition.allCommands.map(\.title)
        let asciiEllipsisTitles = commandTitles.filter { $0.contains("...") }

        XCTAssertTrue(
            asciiEllipsisTitles.isEmpty,
            "Use the native macOS ellipsis glyph in menu titles: \(asciiEllipsisTitles.joined(separator: ", "))"
        )
    }

    func testCommandsExposeNativeHelpAndAccessibilityLabels() {
        XCTAssertTrue(AppCommandDefinition.allCommands.allSatisfy { !$0.helpText.isEmpty })
        XCTAssertTrue(AppCommandDefinition.allCommands.allSatisfy { !$0.accessibilityLabel.isEmpty })

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.allCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["save"]?.helpText, "Save the current Markdown file. (⌘S)")
        XCTAssertEqual(commandsByID["save-all"]?.helpText, "Save every open Markdown document. (⌥⌘S)")
        XCTAssertEqual(commandsByID["save"]?.accessibilityLabel, "Save")
        XCTAssertEqual(
            commandsByID["revert-to-saved"]?.helpText,
            "Discard local edits and restore the last saved document state."
        )
        XCTAssertEqual(commandsByID["revert-to-saved"]?.accessibilityLabel, "Revert to Saved")
    }

    func testMenuCommandsExposeSpecificProductHelpText() {
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.allCommands.map { ($0.id, $0) })

        XCTAssertEqual(commandsByID["new-document"]?.helpText, "Create a new Markdown document. (⌘N)")
        XCTAssertEqual(
            commandsByID["show-document-statistics"]?.helpText,
            "Show word, character, and reading-time statistics."
        )
        XCTAssertEqual(
            commandsByID["go-to-line"]?.helpText,
            "Move the insertion point to a specific source line. (⌥⌘G)"
        )
        XCTAssertEqual(commandsByID["code-block"]?.helpText, "Wrap the current block in a fenced code block. (⌥⌘C)")
        XCTAssertEqual(commandsByID["find"]?.helpText, "Open the native find bar. (⌘F)")
        XCTAssertEqual(
            commandsByID["show-spelling-and-grammar"]?.helpText,
            "Open the native spelling and grammar panel. (⌘:)"
        )
        XCTAssertEqual(commandsByID["source-code-mode"]?.helpText, "Toggle plain Markdown source editing. (⌘/)")
        XCTAssertEqual(commandsByID["alert-note"]?.helpText, "Toggle an alert callout around the selected paragraphs.")
        XCTAssertEqual(
            commandsByID["refresh-math-preview"]?.helpText,
            "Refresh rendered math and diagram previews in the current document."
        )
    }

    func testEveryMenuCommandUsesSpecificHelpCopy() {
        let commandsMissingSpecificHelp = AppCommandDefinition.allCommands.filter {
            $0.helpDescription == nil && AppCommandHelpText.description(for: $0.id) == nil
        }

        XCTAssertTrue(
            commandsMissingSpecificHelp.isEmpty,
            commandsMissingSpecificHelp.map(\.id).joined(separator: ", ")
        )
    }

    func testRiskyAndFileLocationCommandsExposeSpecificHelpText() {
        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.allCommands.map { ($0.id, $0) })

        XCTAssertEqual(commandsByID["save-as"]?.helpText, "Save this document to a new Markdown file. (⇧⌘S)")
        XCTAssertEqual(commandsByID["copy-file-path"]?.helpText, "Copy the current Markdown file's full path. (⌥⇧⌘C)")
        XCTAssertEqual(commandsByID["reveal-in-finder"]?.helpText, "Show the current Markdown file in Finder.")
        XCTAssertEqual(
            commandsByID["delete-line"]?.helpText,
            "Delete every line touched by the current selection. (⇧⌘K)"
        )
    }

    func testNotificationBackedCommandsHaveNotificationNames() {
        // Behavior-mode toggles are notification-kind but render as
        // @AppStorage-bound toggles (behaviorPreferenceTarget != nil) and never
        // post, so they intentionally carry no notification name.
        let notificationCommands = AppCommandDefinition.allCommands.filter {
            $0.kind == .notification && $0.behaviorPreferenceTarget == nil
        }

        XCTAssertFalse(notificationCommands.isEmpty)
        XCTAssertTrue(notificationCommands.allSatisfy { $0.notificationName != nil })
    }

    func testAlwaysEnabledCommandsAreIntentional() {
        let expectedAlwaysEnabledCommandIDs: Set<String> = [
            "new-document",
            "new-tab",
            "new-window",
            "open",
            "open-folder",
            "zoom-in",
            "zoom-out",
            "actual-size",
            "narrow-text-column",
            "widen-text-column",
            "reset-text-column-width",
            "source-code-mode",
            "focus-mode",
            "typewriter-mode",
            "active-line-highlight",
            "show-code-block-line-numbers",
            "wrap-code-block-lines",
        ]

        let alwaysEnabledCommandIDs = Set(AppCommandDefinition.allCommands.filter {
            $0.availability == .always
        }.map(\.id))

        XCTAssertEqual(alwaysEnabledCommandIDs, expectedAlwaysEnabledCommandIDs)
    }

    func testTabNavigationCommandsRequireMultipleOpenDocuments() {
        XCTAssertEqual(AppCommandDefinition.tabNavigationCommands.map(\.id), ["previous-tab", "next-tab"])
        XCTAssertTrue(AppCommandDefinition.tabNavigationCommands.allSatisfy { $0.availability == .multipleDocuments })
        XCTAssertTrue(AppCommandDefinition.tabNavigationCommands.allSatisfy {
            !$0.isEnabled(workspaceFolderAvailable: false, multipleDocumentsAvailable: false)
        })
        XCTAssertTrue(AppCommandDefinition.tabNavigationCommands.allSatisfy {
            $0.isEnabled(workspaceFolderAvailable: false, multipleDocumentsAvailable: true)
        })
    }

    func testResponderBackedCommandsHaveSelectors() {
        let responderCommands = AppCommandDefinition.allCommands.filter { $0.kind == .responderAction }

        XCTAssertFalse(responderCommands.isEmpty)
        XCTAssertTrue(responderCommands.allSatisfy { $0.responderActionSelectorName != nil })
    }

    func testModeCommandsExposePreferenceTargetsForCheckableMenus() {
        XCTAssertEqual(
            AppCommandDefinition.modeCommands.map(\.behaviorPreferenceTarget),
            [.sourceCodeMode, .focusMode, .typewriterMode, .activeLineHighlight]
        )

        let commandsByID = Dictionary(uniqueKeysWithValues: AppCommandDefinition.modeCommands.map { ($0.id, $0) })
        XCTAssertEqual(commandsByID["focus-mode"]?.shortcut?.description, "command+control+o")
        XCTAssertEqual(commandsByID["focus-mode"]?.helpText, "Dim surrounding text and focus the active line. (⌃⌘O)")
        XCTAssertEqual(commandsByID["typewriter-mode"]?.shortcut?.description, "command+control+t")
        XCTAssertEqual(
            commandsByID["typewriter-mode"]?.helpText,
            "Keep the insertion point vertically centered while typing. (⌃⌘T)"
        )
    }

    func testCodeBlockPresentationCommandsExposeCheckableMenuTargets() {
        XCTAssertEqual(
            AppCommandDefinition.codeBlockPresentationCommands.map(\.title),
            ["Show Code Block Line Numbers", "Wrap Code Block Lines"]
        )
        XCTAssertEqual(
            AppCommandDefinition.codeBlockPresentationCommands.map(\.behaviorPreferenceTarget),
            [.codeBlockLineNumbers, .codeBlockLineWrapping]
        )
    }
}

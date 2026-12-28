import AppKit
import SwiftUI

/// A menu may stay open while a document reloads or another tab is installed.
struct RenderedTableMenuTarget {
    let cell: TableCellEditContext
    let sessionID: UUID?
    let textVersion: Int
}

extension MarkdownTextView {
    /// A right-click does not move the caret, so an unselected word would leave
    /// the Writing menu's formatting commands acting on an empty selection. When
    /// nothing is selected (and the click is not inside a table, which manages
    /// its own caret), select the word under the cursor so Bold/Italic/etc. and
    /// the system Writing menu act on it — matching standard editor behavior.
    func selectWordForContextMenuIfNeeded(at charIndex: Int) {
        guard selectedRange().length == 0,
              markdownContainer?.isTableContextAvailable(at: charIndex) != true else {
            return
        }
        let wordRange = selectionRange(
            forProposedRange: NSRange(location: charIndex, length: 0),
            granularity: .selectByWord
        )
        if wordRange.length > 0 {
            setSelectedRange(wordRange)
        }
    }

    func appendWritingContextMenuItems(to menu: NSMenu) {
        let availability = contextMenuAvailability()
        menu.addItem(.separator())

        let writingMenu = NSMenu(title: L("Writing"))
        writingMenu.addItem(paragraphMenuItem(availability: availability))
        writingMenu.addItem(.separator())
        addMenuItems(Self.inlineWritingContextCommands, to: writingMenu, availability: availability)
        writingMenu.addItem(.separator())
        addMenuItems(Self.blockWritingContextCommands, to: writingMenu, availability: availability)
        writingMenu.addItem(.separator())
        addMenuItems(Self.insertWritingContextCommands, to: writingMenu, availability: availability)
        writingMenu.addItem(.separator())
        addMenuItems(Self.cleanupWritingContextCommands, to: writingMenu, availability: availability)

        let item = NSMenuItem(title: L("Writing"), action: nil, keyEquivalent: "")
        item.submenu = writingMenu
        menu.addItem(item)
    }

    /// Appends image actions when the right-click lands on an image: Copy Image
    /// Path / Address (always), and Reveal Image in Finder when the referenced
    /// local file exists. No-op off an image.
    func appendImageContextMenuItems(to menu: NSMenu, atCharacterIndex index: Int) {
        guard let info = imageContextMenuInfo(atCharacterIndex: index) else { return }

        menu.addItem(.separator())

        let copyItem = NSMenuItem(
            title: L(info.localURL != nil ? "Copy Image Path" : "Copy Image Address"),
            action: #selector(copyImageReferenceFromMenu(_:)),
            keyEquivalent: ""
        )
        copyItem.target = self
        copyItem.representedObject = info.localURL?.path ?? info.destination
        copyItem.toolTip = copyItem.title
        menu.addItem(copyItem)

        if let local = info.localURL, FileManager.default.fileExists(atPath: local.path) {
            let revealItem = NSMenuItem(
                title: L("Reveal Image in Finder"),
                action: #selector(revealImageFromMenu(_:)),
                keyEquivalent: ""
            )
            revealItem.target = self
            revealItem.representedObject = local
            revealItem.toolTip = revealItem.title
            menu.addItem(revealItem)
        }
    }

    private func imageContextMenuInfo(atCharacterIndex index: Int) -> (destination: String, localURL: URL?)? {
        guard let container = markdownContainer else {
            return MarkdownImageActionResolver.image(in: string, characterLocation: index, documentURL: nil)
        }

        if let document = container.lastRenderedDocument,
           container.lastRenderedTextVersion == container.textVersion {
            return MarkdownImageActionResolver.image(
                in: document,
                source: string,
                characterLocation: index,
                documentURL: container.documentURL
            )
        }

        return MarkdownImageActionResolver.image(
            in: string,
            characterLocation: index,
            documentURL: container.documentURL
        )
    }

    @objc private func copyImageReferenceFromMenu(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? String else { return }
        MarkdownClipboardCommands.writePlainText(value)
    }

    @objc private func revealImageFromMenu(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func appendTableMenuItems(to menu: NSMenu, for cell: TableCellEditContext? = nil) {
        menu.addItem(.separator())
        let item = NSMenuItem(title: L("Table"), action: nil, keyEquivalent: "")
        item.submenu = tableContextMenu(for: cell)
        menu.addItem(item)
    }

    func tableContextMenu(for cell: TableCellEditContext?) -> NSMenu {
        let menu = NSMenu(title: L("Table"))
        let target: RenderedTableMenuTarget?
        let availability: ContextMenuAvailability
        if let cell, let container = markdownContainer {
            target = RenderedTableMenuTarget(
                cell: cell, sessionID: container.installedDocumentSessionID, textVersion: container.textVersion
            )
            availability = ContextMenuAvailability(
                tableContextAvailable: true, taskContextAvailable: false, codeBlockContextAvailable: false
            )
        } else {
            target = nil
            availability = contextMenuAvailability()
        }
        addMenuSections(
            AppCommandMenuSection.tableFormatMenu,
            to: menu,
            availability: availability,
            tableTarget: target
        )
        return menu
    }

    private struct ContextMenuAvailability {
        let tableContextAvailable: Bool
        let taskContextAvailable: Bool
        let codeBlockContextAvailable: Bool
        var format: MarkdownFormatAvailability?
    }

    private func contextMenuAvailability() -> ContextMenuAvailability {
        let caret = selectedRange().location
        return ContextMenuAvailability(
            tableContextAvailable: markdownContainer?.isTableContextAvailable(at: caret)
                ?? MarkdownTableEditor.isInsideTable(text: string, location: caret, allowHeaderless: true),
            taskContextAvailable: markdownContainer?.isTaskContextAvailable(at: caret) == true,
            codeBlockContextAvailable: markdownContainer?.isCodeBlockContextAvailable(at: caret) == true,
            format: markdownContainer?.currentFormatAvailability(for: selectedRange())
        )
    }

    private func addMenuSections(
        _ sections: [AppCommandMenuSection],
        to menu: NSMenu,
        availability: ContextMenuAvailability,
        tableTarget: RenderedTableMenuTarget? = nil
    ) {
        for (index, section) in sections.enumerated() {
            if index > 0 {
                menu.addItem(.separator())
            }

            addMenuItems(section.commands, to: menu, availability: availability, tableTarget: tableTarget)
        }
    }

    private func addMenuItems(
        _ commands: [AppCommandDefinition],
        to menu: NSMenu,
        availability: ContextMenuAvailability,
        tableTarget: RenderedTableMenuTarget? = nil
    ) {
        for command in commands {
            guard let action = Self.contextAction(for: command.id) else {
                continue
            }

            let item = NSMenuItem(
                title: L(command.title),
                action: action,
                keyEquivalent: command.shortcut?.nsKeyEquivalent ?? ""
            )
            item.keyEquivalentModifierMask = command.shortcut?.nsModifierFlags ?? []
            item.target = markdownContainer
            item.representedObject = tableTarget
            item.toolTip = command.helpText
            item.isEnabled = contextMenuCommandIsEnabled(command, availability: availability)
            menu.addItem(item)
        }
    }

    private func contextMenuCommandIsEnabled(
        _ command: AppCommandDefinition,
        availability: ContextMenuAvailability
    ) -> Bool {
        return command.isEnabled(
            workspaceFolderAvailable: false,
            editableEditorAvailable: markdownContainer != nil,
            tableContextAvailable: availability.tableContextAvailable,
            taskContextAvailable: availability.taskContextAvailable,
            codeBlockContextAvailable: availability.codeBlockContextAvailable,
            formatAvailability: availability.format,
            documentFileAvailable: markdownContainer?.documentURL != nil
        )
    }

    private func paragraphMenuItem(availability: ContextMenuAvailability) -> NSMenuItem {
        let menu = NSMenu(title: L("Paragraph"))
        // The heading-level commands (Paragraph + H1…H6); the relative
        // increase/decrease-level commands trail them in `headingCommands` and are
        // excluded here. Offer the full set so the context menu matches the menu
        // bar's Paragraph menu instead of stopping at Heading 3.
        let levelCommands = AppCommandDefinition.headingCommands.filter {
            $0.id == "paragraph" || $0.id.hasPrefix("heading-")
        }
        addMenuItems(levelCommands, to: menu, availability: availability)

        let item = NSMenuItem(title: L("Paragraph"), action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }

    private static var inlineWritingContextCommands: [AppCommandDefinition] {
        AppCommandDefinition.inlineFormattingCommands.filter {
            $0.id != "clear-formatting" && $0.id != "toggle-comment"
        }
    }

    private static var blockWritingContextCommands: [AppCommandDefinition] {
        AppCommandDefinition.blockFormattingCommands
    }

    private static var insertWritingContextCommands: [AppCommandDefinition] {
        AppCommandDefinition.insertCommands
    }

    private static var cleanupWritingContextCommands: [AppCommandDefinition] {
        AppCommandDefinition.inlineFormattingCommands.filter {
            $0.id == "clear-formatting" || $0.id == "toggle-comment"
        }
    }

    private static func contextAction(for commandID: String) -> Selector? {
        switch commandID {
        case "paragraph":
            return #selector(MarkdownTextViewContainer.applyParagraphStyle)
        case "heading-1":
            return #selector(MarkdownTextViewContainer.applyHeading1Style)
        case "heading-2":
            return #selector(MarkdownTextViewContainer.applyHeading2Style)
        case "heading-3":
            return #selector(MarkdownTextViewContainer.applyHeading3Style)
        case "heading-4":
            return #selector(MarkdownTextViewContainer.applyHeading4Style)
        case "heading-5":
            return #selector(MarkdownTextViewContainer.applyHeading5Style)
        case "heading-6":
            return #selector(MarkdownTextViewContainer.applyHeading6Style)
        case "bold":
            return #selector(MarkdownTextViewContainer.applyStrongStyle)
        case "italic":
            return #selector(MarkdownTextViewContainer.applyEmphasisStyle)
        case "underline":
            return #selector(MarkdownTextViewContainer.applyUnderlineStyle)
        case "strikethrough":
            return #selector(MarkdownTextViewContainer.applyStrikethroughStyle)
        case "highlight":
            return #selector(MarkdownTextViewContainer.applyHighlightStyle)
        case "code":
            return #selector(MarkdownTextViewContainer.applyCodeStyle)
        case "link":
            return #selector(MarkdownTextViewContainer.applyLinkStyle)
        case "wikilink":
            return #selector(MarkdownTextViewContainer.applyWikilinkStyle)
        case "toggle-comment":
            return #selector(MarkdownTextViewContainer.applyHTMLCommentStyle)
        case "open-link":
            return #selector(MarkdownTextViewContainer.openCurrentLink)
        case "blockquote":
            return #selector(MarkdownTextViewContainer.applyBlockquoteStyle)
        case "bulleted-list":
            return #selector(MarkdownTextViewContainer.applyUnorderedListStyle)
        case "numbered-list":
            return #selector(MarkdownTextViewContainer.applyOrderedListStyle)
        case "task-list":
            return #selector(MarkdownTextViewContainer.applyTaskListStyle)
        case "toggle-task-checkbox":
            return #selector(MarkdownTextViewContainer.toggleTaskCheckboxAtCaret)
        case "increase-indent":
            return #selector(MarkdownTextViewContainer.increaseIndent)
        case "decrease-indent":
            return #selector(MarkdownTextViewContainer.decreaseIndent)
        case "code-block":
            return #selector(MarkdownTextViewContainer.applyCodeBlockStyle)
        case "inline-math":
            return #selector(MarkdownTextViewContainer.applyInlineMathStyle)
        case "refresh-math-preview":
            return #selector(MarkdownTextViewContainer.refreshRenderedPreviews)
        case "math-block":
            return #selector(MarkdownTextViewContainer.applyMathBlockStyle)
        case "thematic-break":
            return #selector(MarkdownTextViewContainer.applyThematicBreakStyle)
        case "insert-table":
            return #selector(MarkdownTextViewContainer.insertTableScaffold)
        case "hard-line-break":
            return #selector(MarkdownTextViewContainer.applyHardLineBreakStyle)
        case "footnote":
            return #selector(MarkdownTextViewContainer.applyFootnoteStyle)
        case "image":
            return #selector(MarkdownTextViewContainer.applyImageStyle)
        case "image-file":
            return #selector(MarkdownTextViewContainer.insertImageFileReference)
        case "clear-formatting":
            return #selector(MarkdownTextViewContainer.clearFormatting)
        case "table-insert-row-above":
            return #selector(MarkdownTextViewContainer.insertTableRowAbove)
        case "table-insert-row-below":
            return #selector(MarkdownTextViewContainer.insertTableRowBelow)
        case "table-insert-column-left":
            return #selector(MarkdownTextViewContainer.insertTableColumnLeft)
        case "table-insert-column-right":
            return #selector(MarkdownTextViewContainer.insertTableColumnRight)
        case "table-delete-row":
            return #selector(MarkdownTextViewContainer.deleteTableRow)
        case "table-delete-column":
            return #selector(MarkdownTextViewContainer.deleteTableColumn)
        case "table-move-row-up":
            return #selector(MarkdownTextViewContainer.moveTableRowUp)
        case "table-move-row-down":
            return #selector(MarkdownTextViewContainer.moveTableRowDown)
        case "table-move-column-left":
            return #selector(MarkdownTextViewContainer.moveTableColumnLeft)
        case "table-move-column-right":
            return #selector(MarkdownTextViewContainer.moveTableColumnRight)
        case "table-align-column-left":
            return #selector(MarkdownTextViewContainer.alignTableColumnLeft)
        case "table-align-column-center":
            return #selector(MarkdownTextViewContainer.alignTableColumnCenter)
        case "table-align-column-right":
            return #selector(MarkdownTextViewContainer.alignTableColumnRight)
        case "table-clear-column-alignment":
            return #selector(MarkdownTextViewContainer.clearTableColumnAlignment)
        case "table-reflow":
            return #selector(MarkdownTextViewContainer.reflowTable)
        case "table-sort-ascending":
            return #selector(MarkdownTextViewContainer.sortTableColumnAscending)
        case "table-sort-descending":
            return #selector(MarkdownTextViewContainer.sortTableColumnDescending)
        default:
            return nil
        }
    }
}

private extension AppCommandShortcut {
    var nsKeyEquivalent: String {
        key == "return" ? "\r" : key
    }

    var nsModifierFlags: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers.contains(.command) {
            flags.insert(.command)
        }
        if modifiers.contains(.option) {
            flags.insert(.option)
        }
        if modifiers.contains(.shift) {
            flags.insert(.shift)
        }
        if modifiers.contains(.control) {
            flags.insert(.control)
        }
        return flags
    }
}

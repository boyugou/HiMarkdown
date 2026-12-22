import SwiftUI

extension HiMarkdownCommands {
    @ViewBuilder
    func commandButton(_ command: AppCommandDefinition) -> some View {
        let commandEnabled = command.isEnabled(
            workspaceFolderAvailable: workspaceFolderAvailable == true,
            editableEditorAvailable: editorFocus == .document,
            tableCellEditorAvailable: editorFocus == .tableCell,
            documentOpen: documentOpen == true,
            tableContextAvailable: tableContextAvailable == true,
            taskContextAvailable: taskContextAvailable == true,
            codeBlockContextAvailable: codeBlockContextAvailable == true,
            formatAvailability: formatAvailability,
            documentFileAvailable: documentFileAvailable == true,
            recentlyClosedDocumentAvailable: recentlyClosedDocumentAvailable == true,
            closeableDocumentAvailable: closeableDocumentAvailable == true,
            revertableDocumentAvailable: revertableDocumentAvailable == true,
            saveableDocumentsAvailable: saveableDocumentsAvailable == true,
            multipleDocumentsAvailable: multipleDocumentsAvailable == true
        )

        if let shortcut = command.shortcut {
            Button(L(command.title)) {
                command.perform()
            }
            .keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.modifiers)
            .disabled(!commandEnabled)
            .help(command.helpText)
            .accessibilityLabel(command.accessibilityLabel)
        } else {
            Button(L(command.title)) {
                command.perform()
            }
            .disabled(!commandEnabled)
            .help(command.helpText)
            .accessibilityLabel(command.accessibilityLabel)
        }
    }
}

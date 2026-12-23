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

        Group {
            if let target = command.behaviorPreferenceTarget {
                CommandPreferenceToggle(command, target: target)
            } else {
                Button(L(command.title)) { command.perform() }
                    .keyboardShortcut(command.shortcut.map {
                        KeyboardShortcut($0.keyEquivalent, modifiers: $0.modifiers)
                    })
                    .help(command.helpText)
                    .accessibilityLabel(command.accessibilityLabel)
            }
        }
        .disabled(!commandEnabled)
    }
}

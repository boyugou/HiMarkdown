import SwiftUI

extension HiMarkdownCommands {
    @ViewBuilder
    var fileCreationAndOpeningItems: some View {
        ForEach(AppCommandDefinition.documentCreationCommands) { command in
            commandButton(command)
        }

        openRecentMenu

        ForEach(AppCommandDefinition.workspaceOpeningCommands) { command in
            commandButton(command)
        }

        Divider()

        ForEach(AppCommandDefinition.documentReopeningCommands) { command in
            commandButton(command)
        }
    }

    @ViewBuilder
    var fileSavingAndRecoveryItems: some View {
        ForEach(AppCommandDefinition.documentClosingCommands) { command in
            commandButton(command)
        }

        Divider()

        ForEach(AppCommandDefinition.documentSavingCommands) { command in
            commandButton(command)
        }

        ForEach(AppCommandDefinition.documentFileCommands) { command in
            commandButton(command)
        }

        Divider()

        ForEach(AppCommandDefinition.documentRecoveryCommands) { command in
            commandButton(command)
        }
    }

    @ViewBuilder
    var filePrintItems: some View {
        ForEach(AppCommandDefinition.documentPrintCommands) { command in
            commandButton(command)
        }
    }
}

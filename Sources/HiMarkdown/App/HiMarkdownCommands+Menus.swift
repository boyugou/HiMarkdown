import PlatformKit
import SwiftUI

extension HiMarkdownCommands {
    @ViewBuilder
    var helpMenuItems: some View {
        if let policy = MarkdownLinks.privacyPolicy {
            Link(L("Privacy Policy"), destination: policy)
        }

        Button(L("Acknowledgements…")) {
            openWindow(id: "acknowledgements")
        }
    }

    var openRecentMenu: some View {
        Menu(L("Open Recent")) {
            if recentDocuments.isEmpty {
                Button(L(RecentDocumentsMenuModel.emptyStateTitle)) {}
                    .disabled(true)
                    .help(L(RecentDocumentsMenuModel.emptyStateHelpText))
                    .accessibilityLabel(L(RecentDocumentsMenuModel.emptyStateTitle))
            } else {
                ForEach(recentDocuments.items) { item in
                    Button(item.title) {
                        NotificationCenter.default.post(name: .openHiMarkdownFileURL, object: item.url)
                    }
                    .help(item.helpText)
                    .accessibilityLabel(item.accessibilityLabel)
                }

                Divider()
            }

            Button(L(RecentDocumentsMenuModel.clearTitle)) {
                RecentDocumentsStore.shared.clear()
                RecentDocumentRegistry().clear()
            }
            .disabled(!recentDocuments.canClear)
            .help(L(RecentDocumentsMenuModel.clearHelpText))
            .accessibilityLabel(L(RecentDocumentsMenuModel.clearTitle))
        }
    }

    var paragraphFormatMenu: some View {
        Menu(L("Paragraph")) {
            commandSections(AppCommandMenuSection.paragraphFormatMenu)
        }
    }

    /// Top-level Paragraph menu: block-level commands (headings, lists, quotes,
    /// code blocks, thematic break) reachable in one click from the menu bar.
    var paragraphMenu: some Commands {
        CommandMenu(L("Paragraph")) {
            commandSections(AppCommandMenuSection.paragraphFormatMenu)
            Divider()
            alertMenu
        }
    }

    /// Submenu of the five alert-callout toggles.
    var alertMenu: some View {
        Menu(L("Alert")) {
            ForEach(AppCommandDefinition.alertCommands) { command in
                commandButton(command)
            }
        }
    }

    /// Top-level Format menu: inline styling and insertable atoms (link,
    /// image, footnote, math, …) live directly under Format with section
    /// dividers so wrap/link/image are reachable in a single drop. Table
    /// editing stays in its own sub-menu (many commands, benefits from
    /// grouping).
    var formatMenu: some Commands {
        CommandMenu(L("Format")) {
            commandSections(AppCommandMenuSection.inlineFormatMenu)
            Divider()
            commandSections(AppCommandMenuSection.insertFormatMenu)
            Divider()
            tableFormatMenu
        }
    }

    var inlineFormatMenu: some View {
        Menu(L("Inline Style")) {
            commandSections(AppCommandMenuSection.inlineFormatMenu)
        }
    }

    var insertFormatMenu: some View {
        Menu(L("Insert")) {
            commandSections(AppCommandMenuSection.insertFormatMenu)
        }
    }

    var tableFormatMenu: some View {
        Menu(L("Table")) {
            commandSections(AppCommandMenuSection.tableFormatMenu)
        }
    }

    var exportMenu: some View {
        Menu(L("Export")) {
            commandSections(AppCommandMenuSection.exportMenu)
        }
    }

    var fileLocationMenu: some View {
        Menu(L("File Location")) {
            commandSections(AppCommandMenuSection.fileLocationMenu)
        }
    }

    var modeMenu: some View {
        Menu(L("Editor Mode")) {
            ForEach(AppCommandDefinition.modeCommands) { command in
                commandButton(command)
            }
        }
    }

    var textWidthMenu: some View {
        Menu(L("Text Width")) {
            commandSections(AppCommandMenuSection.textWidthMenu)
        }
    }

    var codeBlockPresentationMenu: some View {
        Menu(L("Code Blocks")) {
            ForEach(AppCommandDefinition.codeBlockPresentationCommands) { command in
                commandButton(command)
            }
        }
    }

    @ViewBuilder
    func preferenceToggle(_ toggle: AppMenuToggleDefinition, isOn: Binding<Bool>) -> some View {
        if let shortcut = toggle.shortcut {
            Toggle(L(toggle.title), isOn: isOn)
                .keyboardShortcut(shortcut.keyEquivalent, modifiers: shortcut.modifiers)
                .help(toggle.helpTextWithShortcut)
                .accessibilityLabel(toggle.localizedAccessibilityLabel)
        } else {
            Toggle(L(toggle.title), isOn: isOn)
                .help(toggle.localizedHelpText)
                .accessibilityLabel(toggle.localizedAccessibilityLabel)
        }
    }

    var findMenu: some View {
        Menu(L("Find")) {
            ForEach(AppCommandDefinition.findCommands) { command in
                commandButton(command)
            }

            Divider()

            ForEach(AppCommandDefinition.folderFindCommands) { command in
                commandButton(command)
            }
        }
    }

    @ViewBuilder
    var textEditingToolsMenu: some View {
        Menu(L("Spelling and Grammar")) {
            ForEach(AppCommandDefinition.textSystemCommands) { command in
                commandButton(command)
            }
        }

        Menu(L("Substitutions")) {
            ForEach(AppCommandDefinition.textSubstitutionCommands) { command in
                commandButton(command)
            }
        }

        preferenceToggle(AppMenuToggleDefinition.smartPunctuation, isOn: $smartPunctuation)

        Menu(L("Transformations")) {
            ForEach(AppCommandDefinition.textTransformationCommands) { command in
                commandButton(command)
            }
        }
    }

    @ViewBuilder
    func commandSections(_ sections: [AppCommandMenuSection]) -> some View {
        ForEach(sections.indices, id: \.self) { index in
            if index > sections.startIndex {
                Divider()
            }

            ForEach(sections[index].commands) { command in
                commandButton(command)
            }
        }
    }
}

private extension AppMenuToggleDefinition {
    var helpTextWithShortcut: String {
        shortcut.map { "\(localizedHelpText) (\($0.displayDescription))" } ?? localizedHelpText
    }
}

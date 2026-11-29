import SwiftUI

extension HiMarkdownCommands {
    /// Top-level Theme menu for quick theme switching. Lists built-in themes
    /// plus any user themes; the active one shows a checkmark. "Match System
    /// Appearance" switches to the auto light/dark pairing.
    var themeMenu: some Commands {
        CommandMenu(L("Theme")) {
            // Reading the revision inside the builder makes the menu rebuild
            // when Settings creates/deletes a user theme.
            ForEach(ThemeStore().allThemes().filter { _ in userThemesRevision >= 0 }) { theme in
                Toggle(theme.displayName(localize: L), isOn: Binding(
                    get: { !autoThemeByAppearance && selectedThemeID == theme.id.uuidString },
                    set: { isOn in
                        if isOn {
                            selectMenuTheme(theme)
                        }
                    }
                ))
            }

            Divider()

            Toggle(L("Match System Appearance"), isOn: Binding(
                get: { autoThemeByAppearance },
                set: { setMenuAutoThemeByAppearance($0) }
            ))
        }
    }

    private func selectMenuTheme(_ theme: EditorTheme) {
        autoThemeByAppearance = false
        selectedThemeID = theme.id.uuidString
        AppAppearanceMode.applyStored()
    }

    private func setMenuAutoThemeByAppearance(_ isEnabled: Bool) {
        autoThemeByAppearance = isEnabled
        AppAppearanceMode.applyStored()
    }
}

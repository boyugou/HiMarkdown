import PlatformKit
import SwiftUI

/// Auto-switches the active theme with the system appearance: a light theme by
/// day, a dark theme by night. When on, these slots replace the single selected
/// theme in the main list.
struct ThemeAppearanceMatchSection: View {
    @Binding var autoByAppearance: Bool
    @Binding var lightThemeID: String
    @Binding var darkThemeID: String

    let allThemes: [EditorTheme]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Toggle(L("Match theme to system appearance"), isOn: Binding(
                get: { autoByAppearance },
                set: { autoByAppearance = $0; AppAppearanceMode.applyStored() }
            ))
            .font(.callout)
            if autoByAppearance {
                HStack(spacing: Spacing.xLarge) {
                    themeSlotPicker(L("Light"), selection: Binding(
                        get: { lightThemeID.isEmpty ? EditorTheme.daylight.id.uuidString : lightThemeID },
                        set: { lightThemeID = $0 }
                    ))
                    themeSlotPicker(L("Dark"), selection: Binding(
                        get: { darkThemeID.isEmpty ? EditorTheme.midnight.id.uuidString : darkThemeID },
                        set: { darkThemeID = $0 }
                    ))
                }
                Text(
                    L(
                        "Used instead of the single selected theme above. Unset slots fall back to the built-in light and dark themes."
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(Spacing.large)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func themeSlotPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(allThemes) { theme in
                Text(theme.displayName(localize: L)).tag(theme.id.uuidString)
            }
        }
        .frame(maxWidth: 220)
    }
}

/// Collapsible CSS editor appended to HTML-based exports (HTML/PDF/PNG/Print).
/// It is intentionally separate from live editor theming because the export
/// pipeline renders through WebKit, while the editor uses native token colors.
struct ThemeCustomExportCSSSection: View {
    @Binding var showCustomCSS: Bool
    @Binding var customExportCSS: String

    var body: some View {
        DisclosureGroup(isExpanded: $showCustomCSS) {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(
                    L(
                        "Appended after the default stylesheet of HTML, PDF, PNG, and printed output, so your rules win. Does not affect the live editor."
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
                TextEditor(text: $customExportCSS)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 90)
                    .overlay(RoundedRectangle(cornerRadius: CornerRadius.mark).stroke(.quaternary))
            }
            .padding(.top, Spacing.xSmall)
        } label: {
            Label(L("Custom Export CSS"), systemImage: "curlybraces").font(.callout)
        }
        .padding(Spacing.large)
    }
}

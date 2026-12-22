import PlatformKit
import SwiftUI

struct ThemeListRow: View {
    let theme: EditorTheme
    let isSelected: Bool

    var body: some View {
        HStack(spacing: Spacing.medium) {
            ThemeSwatches(theme: theme)
                .accessibilityHidden(true)
            Text(theme.displayName(localize: L))
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
                    .font(.caption)
                    .accessibilityLabel(L("Selected theme"))
            }
            Spacer()
            if !theme.isBuiltIn {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
                    .font(.caption2)
                    .accessibilityHidden(true)
            }
        }
    }
}

struct ThemeSwatches: View {
    let theme: EditorTheme

    var body: some View {
        let palette = ThemePalette(theme: theme)
        HStack(spacing: Spacing.xxSmall) {
            ForEach([ThemeColorToken.background, .text, .accent], id: \.self) { token in
                RoundedRectangle(cornerRadius: CornerRadius.bar)
                    .fill(Color(nsColor: palette.color(token)))
                    .frame(width: 12, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: CornerRadius.bar).stroke(.quaternary))
            }
        }
    }
}

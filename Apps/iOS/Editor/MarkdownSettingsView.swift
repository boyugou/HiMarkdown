import EditorKit
import MarkdownRender
import PlatformKit
import SwiftUI

/// Reader settings presented as a sheet from the editor: the editor theme, body
/// text size, and typing preferences. Each change writes through
/// `EditorPreferenceStore` and calls `onApply` so the open editor re-renders in
/// the new settings immediately.
struct MarkdownSettingsView: View {
    /// Re-renders the open editor after a setting changes.
    let onApply: () -> Void
    /// Dismisses the sheet.
    let onDone: () -> Void

    @State private var selectedThemeID: UUID = EditorPreferenceStore.selectedTheme.id
    @State private var bodyFontSize: Double = EditorPreferenceStore.bodyFontSize
    @State private var accentID: String = EditorPreferenceStore.accentColorID
    @State private var correctsSpelling: Bool = EditorPreferenceStore.correctsSpelling
    @State private var smartPunctuation: Bool = EditorPreferenceStore.smartPunctuation
    @State private var loadRemoteImages: Bool = EditorPreferenceStore.loadRemoteImages
    @State private var preferEmDashes: Bool = EditorPreferenceStore.preferEmDashes
    @State private var movedLinks: MovedLinksPolicy = EditorPreferenceStore.movedLinks

    private let themes = EditorTheme.builtInThemes

    var body: some View {
        NavigationStack {
            Form {
                themeSection
                accentSection
                textSection
                spellingSection
                punctuationSection
                imagesSection
                linksSection
                PDFSettingsSection()
                aboutSection
            }
            .navigationTitle(L("Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("Done")) { onDone() }
                }
            }
        }
    }

    private var themeSection: some View {
        Section {
            ForEach(themes, id: \.id) { theme in
                Button {
                    selectedThemeID = theme.id
                    EditorPreferenceStore.selectedTheme = theme
                    onApply()
                } label: {
                    HStack(spacing: Spacing.large) {
                        ThemeSwatch(theme: theme)
                        Text(theme.displayName(localize: { L($0) }))
                            .foregroundStyle(.primary)
                        Spacer()
                        if theme.id == selectedThemeID {
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                // A Button's label is tinted with the accent color inside a Form;
                // .plain restores the primary label so the row reads as a
                // selection row (name + checkmark), not a link list.
                .buttonStyle(.plain)
            }
        } header: {
            Text(L("Theme"))
        } footer: {
            Text(L("System follows your device's light or dark setting. Other themes set their own colors."))
        }
    }

    private var accentSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.xLarge) {
                    ForEach(MarkdownAccent.all, id: \.id) { accent in
                        Button {
                            accentID = accent.id
                            EditorPreferenceStore.accentColorID = accent.id
                            MarkdownAccent.applyToConnectedScenes()
                        } label: {
                            Circle()
                                .fill(Color(uiColor: accent.color))
                                .frame(width: 28, height: 28)
                                .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                                .padding(Spacing.xSmall)
                                .overlay(Circle().strokeBorder(
                                    Color.primary.opacity(accent.id == accentID ? 0.8 : 0),
                                    lineWidth: 2
                                ))
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(L(accent.name)))
                        .accessibilityAddTraits(accent.id == accentID ? .isSelected : [])
                    }
                }
                .padding(.vertical, Spacing.small)
            }
            .listRowInsets(EdgeInsets(
                top: Spacing.xxSmall, leading: Spacing.xLarge, bottom: Spacing.xxSmall, trailing: Spacing.medium
            ))
        } header: {
            Text(L("Accent Color"))
        } footer: {
            Text(L("Tints the folders, selection, and controls across the app."))
        }
    }

    private var textSection: some View {
        Section {
            HStack {
                Image(systemName: "textformat.size.smaller").foregroundStyle(.secondary)
                Slider(
                    value: $bodyFontSize,
                    in: EditorPreferenceStore.minBodyFontSize...EditorPreferenceStore.maxBodyFontSize,
                    step: 1
                ) { Text(L("Text Size")) }
                    .onChange(of: bodyFontSize) { _, newValue in
                        EditorPreferenceStore.bodyFontSize = newValue
                        onApply()
                    }
                Image(systemName: "textformat.size.larger").foregroundStyle(.secondary)
            }
            HStack {
                Text(L("Text Size"))
                Spacer()
                Text("\(Int(bodyFontSize)) pt").foregroundStyle(.secondary).monospacedDigit()
            }
        } header: {
            Text(L("Text"))
        }
    }

    private var spellingSection: some View {
        Section {
            Toggle(isOn: $correctsSpelling) {
                Text(L("Correct Spelling Automatically"))
            }
            .onChange(of: correctsSpelling) { _, newValue in
                EditorPreferenceStore.correctsSpelling = newValue
                onApply()
            }
        } header: {
            Text(L("Editing"))
        } footer: {
            Text(L("Code, math, link addresses, HTML and front matter always stay as you type them."))
        }
    }

    private var punctuationSection: some View {
        Section {
            Toggle(isOn: $smartPunctuation) {
                Text(L("Smart Punctuation"))
            }
            .onChange(of: smartPunctuation) { _, newValue in
                EditorPreferenceStore.smartPunctuation = newValue
                onApply()
            }
            Toggle(isOn: $preferEmDashes) {
                Text(L("Prefer Em Dashes"))
            }
            .onChange(of: preferEmDashes) { _, newValue in
                EditorPreferenceStore.preferEmDashes = newValue
                onApply()
            }
            .disabled(!smartPunctuation)
        } footer: {
            Text(L(
                "As you type, straight quotes become curly quotes and two hyphens become an en dash (–). Prefer Em Dashes makes them an em dash (—) instead."
            ))
        }
    }

    private var linksSection: some View {
        Section {
            Picker(L("When a linked file is renamed or moved"), selection: $movedLinks) {
                Text(L("Ask")).tag(MovedLinksPolicy.ask)
                Text(L("Update Links")).tag(MovedLinksPolicy.update)
                Text(L("Leave Links Unchanged")).tag(MovedLinksPolicy.leave)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            .onChange(of: movedLinks) { _, newValue in EditorPreferenceStore.movedLinks = newValue }
        } header: {
            Text(L("When a linked file is renamed or moved"))
        }
    }

    private var imagesSection: some View {
        Section {
            Toggle(isOn: $loadRemoteImages) {
                Text(L("Load Remote Images"))
            }
            .onChange(of: loadRemoteImages) { _, newValue in
                EditorPreferenceStore.loadRemoteImages = newValue
                onApply()
            }
        } header: {
            Text(L("Images"))
        } footer: {
            Text(
                L(
                    "Fetches images at http and https addresses so they display inline. Each fetch contacts the image's host, which can reveal your IP address and that you opened the document."
                )
            )
        }
    }

    private var aboutSection: some View {
        Section {
            HStack {
                Text(L("Version"))
                Spacer()
                Text(Self.appVersion).foregroundStyle(.secondary)
            }
            if let policy = MarkdownLinks.privacyPolicy {
                Link(L("Privacy Policy"), destination: policy)
            }
        } header: {
            Text(L("About"))
        }
    }

    private static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

/// A small rounded preview of a theme: its background with a text bar and an
/// accent dot, so the picker reads at a glance without opening each theme.
private struct ThemeSwatch: View {
    let theme: EditorTheme

    var body: some View {
        let palette = ThemePalette(theme: theme)
        RoundedRectangle(cornerRadius: CornerRadius.control, style: .continuous)
            .fill(Color(palette.color(.background)))
            .frame(width: 44, height: 32)
            .overlay(
                HStack(spacing: Spacing.xSmall) {
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Capsule().fill(Color(palette.color(.text))).frame(width: 20, height: 3)
                        Capsule().fill(Color(palette.color(.secondaryText))).frame(width: 14, height: 3)
                    }
                    Circle().fill(Color(palette.color(.accent))).frame(width: 7, height: 7)
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: CornerRadius.control, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
    }
}

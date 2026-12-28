import SwiftUI

/// Light and dark mode, everything about code blocks, and exported files.
struct AppearanceSettingsView: View {
    @AppStorage(EditorPreferences.appearanceModeKey)
    private var appearanceModeRaw = EditorPreferences.defaultAppearanceMode
    @AppStorage(EditorPreferences.codeBlockThemeKey)
    private var codeBlockThemeRaw = EditorPreferences.defaultCodeBlockTheme
    @AppStorage(EditorPreferences.codeBlockLineNumbersKey)
    private var codeBlockLineNumbers = EditorPreferences.defaultCodeBlockLineNumbers
    @AppStorage(EditorPreferences.codeBlockLineWrappingKey)
    private var codeBlockLineWrapping = EditorPreferences.defaultCodeBlockLineWrapping
    @AppStorage(EditorPreferences.codeBlockTabWidthKey)
    private var codeBlockTabWidth = EditorPreferences.defaultCodeBlockTabWidth
    @AppStorage(EditorPreferences.defaultCodeBlockLanguageKey)
    private var defaultCodeBlockLanguage = EditorPreferences.defaultCodeBlockLanguage
    @AppStorage(EditorPreferences.exportMatchesEditorAppearanceKey)
    private var exportMatchesEditorAppearance =
        EditorPreferences.defaultExportMatchesEditorAppearance
    @AppStorage(EditorPreferences.revealExportedFileKey)
    private var revealExportedFile = EditorPreferences.defaultRevealExportedFile
    @AppStorage(EditorPreferences.exportDefaultFolderKey)
    private var exportDefaultFolderRaw = EditorPreferences.defaultExportDefaultFolder.rawValue
    @AppStorage(EditorPreferences.gestureZoomKey)
    private var gestureZoom = EditorPreferences.defaultGestureZoom

    private var codeBlockTheme: Binding<CodeBlockTheme> {
        Binding(
            get: { CodeBlockTheme(rawValue: codeBlockThemeRaw) ?? .auto },
            set: { codeBlockThemeRaw = $0.rawValue }
        )
    }

    private var codeBlockLanguage: Binding<String> {
        Binding(
            get: { EditorPreferences.sanitizedCodeBlockLanguage(defaultCodeBlockLanguage) },
            set: { defaultCodeBlockLanguage = EditorPreferences.sanitizedCodeBlockLanguage($0) }
        )
    }

    private var appearanceMode: Binding<AppAppearanceMode> {
        Binding(
            get: { AppAppearanceMode(rawValue: appearanceModeRaw) ?? .system },
            set: { appearanceModeRaw = $0.rawValue }
        )
    }

    private var exportDefaultFolder: Binding<ExportDefaultFolder> {
        Binding(
            get: { ExportDefaultFolder(rawValue: exportDefaultFolderRaw) ?? .automatic },
            set: { exportDefaultFolderRaw = $0.rawValue }
        )
    }

    var body: some View {
        Form {
            Section(L("Appearance")) {
                Picker(L("Mode"), selection: appearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: appearanceModeRaw) { _, _ in
                    AppAppearanceMode.applyStored()
                }
                Toggle(L("Zoom with pinch or ⌘-scroll"), isOn: $gestureZoom)
            }

            Section(L("Code Blocks")) {
                Picker(L("Theme"), selection: codeBlockTheme) {
                    ForEach(CodeBlockTheme.allCases) { theme in
                        Text(theme.displayName(localize: L)).tag(theme)
                    }
                }
                .pickerStyle(.segmented)
                Toggle(L("Show line numbers"), isOn: $codeBlockLineNumbers)
                Toggle(L("Wrap long lines"), isOn: $codeBlockLineWrapping)
                Picker(L("Tab width"), selection: $codeBlockTabWidth) {
                    ForEach([2, 4, 8], id: \.self) { width in
                        Text(String(format: L("%d spaces"), width)).tag(width)
                    }
                }
                Picker(L("Default Language"), selection: codeBlockLanguage) {
                    Text(L("No Default")).tag(EditorPreferences.defaultCodeBlockLanguage)
                    Divider()
                    ForEach(CodeFenceLanguageCompletion.languages, id: \.self) { language in
                        Text(language).tag(language)
                    }
                }
                Text(L("Used for code blocks inserted from the Format menu or the context menu."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(L("Export")) {
                Toggle(L("Export using the current theme"), isOn: $exportMatchesEditorAppearance)
                Text(
                    L(
                        "HTML and PDF export use the editor's theme colors. Turn off for a neutral light page (e.g. for printing)."
                    )
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Picker(L("Default export folder"), selection: exportDefaultFolder) {
                    ForEach(ExportDefaultFolder.allCases) { folder in
                        Text(folder.displayName).tag(folder)
                    }
                }
                Toggle(L("Reveal exported file in Finder"), isOn: $revealExportedFile)
            }

            Section(L("System Integration")) {
                LabeledContent(L("Accent Color")) {
                    Text(L("Uses the system accent from System Settings"))
                        .foregroundStyle(.secondary)
                }
            }

            SettingsResetSection(
                confirmationTitle: "Reset Appearance settings to their defaults?"
            ) {
                EditorPreferences.resetKeys(EditorPreferences.appearanceResetKeys)
                appearanceModeRaw = EditorPreferences.defaultAppearanceMode
                codeBlockThemeRaw = EditorPreferences.defaultCodeBlockTheme
                codeBlockLineNumbers = EditorPreferences.defaultCodeBlockLineNumbers
                codeBlockLineWrapping = EditorPreferences.defaultCodeBlockLineWrapping
                codeBlockTabWidth = EditorPreferences.defaultCodeBlockTabWidth
                defaultCodeBlockLanguage = EditorPreferences.defaultCodeBlockLanguage
                gestureZoom = EditorPreferences.defaultGestureZoom
                exportMatchesEditorAppearance = EditorPreferences.defaultExportMatchesEditorAppearance
                revealExportedFile = EditorPreferences.defaultRevealExportedFile
                exportDefaultFolderRaw = EditorPreferences.defaultExportDefaultFolder.rawValue
                AppAppearanceMode.applyStored()
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480)
        .padding()
    }
}

import AppKit
import PlatformKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings tab for color themes: pick the active theme, duplicate any theme
/// into an editable copy, and edit a user theme's per-token colors, name, or
/// delete it. Built-in themes are read-only (duplicate to customize). The
/// selected theme id is persisted under `ThemeStore.selectedIDKey`, which the
/// editor observes to re-render live.
struct ThemeSettingsView: View {
    @AppStorage(ThemeStore.selectedIDKey)
    private var selectedID = ""
    @AppStorage(ThemeStore.autoByAppearanceKey)
    private var autoByAppearance = false
    @AppStorage(ThemeStore.lightThemeIDKey)
    private var lightThemeID = ""
    @AppStorage(ThemeStore.darkThemeIDKey)
    private var darkThemeID = ""
    @AppStorage(EditorPreferences.customExportCSSKey)
    private var customExportCSS = EditorPreferences.defaultCustomExportCSS
    @State private var userThemes: [EditorTheme] = []
    @State private var editingID: UUID?
    @State private var showCustomCSS = false

    private let store = ThemeStore()

    private var allThemes: [EditorTheme] { EditorTheme.builtInThemes + userThemes }

    private var selectedThemeID: UUID {
        UUID(uuidString: selectedID) ?? EditorTheme.system.id
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                themeList
                Divider()
                detail
            }
            Divider()
            ThemeAppearanceMatchSection(
                autoByAppearance: $autoByAppearance,
                lightThemeID: $lightThemeID,
                darkThemeID: $darkThemeID,
                allThemes: allThemes
            )
            Divider()
            ThemeCustomExportCSSSection(showCustomCSS: $showCustomCSS, customExportCSS: $customExportCSS)
        }
        // Top padding clears the macOS Settings window toolbar overlay; without
        // it the first List row and the detail panel's title slide under the
        // toolbar. Form-based tabs get this inset for free.
        .padding(.top, Spacing.large)
        .frame(minWidth: 680, minHeight: 560)
        .onAppear { userThemes = store.userThemes() }
    }

    // MARK: List

    private var themeList: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(allThemes, selection: Binding(
                get: { editingID ?? selectedThemeID },
                set: { newID in
                    editingID = newID
                    // Selecting a theme applies it immediately (a live preview),
                    // so a click visibly changes the editor rather than only
                    // moving the detail pane. Editing a user theme still works:
                    // the selected theme is the active one, so its edits show live.
                    if let newID, newID != selectedThemeID { applySelection(newID) }
                }
            )) { theme in
                ThemeListRow(theme: theme, isSelected: theme.id == selectedThemeID)
                    .tag(theme.id)
                    .contentShape(Rectangle())
            }

            Divider()
            HStack(spacing: Spacing.small) {
                Spacer()
                Button { importTheme() } label: { Image(systemName: "square.and.arrow.down") }
                    .buttonStyle(.borderless)
                    .help(L("Import Theme… (.json)"))
                    .accessibilityLabel(L("Import theme"))
            }
            .padding(Spacing.medium)
        }
        .frame(width: 220)
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        let theme = allThemes.first { $0.id == (editingID ?? selectedThemeID) } ?? .system
        VStack(spacing: 0) {
            ThemeSample(theme: theme)
                .frame(minHeight: 180, maxHeight: theme.isBuiltIn ? .infinity : 200)
            Divider()
            if theme.isBuiltIn {
                ThemeBuiltInDetail(
                    theme: theme,
                    duplicate: { duplicate(theme) },
                    export: { export(theme) }
                )
            } else {
                ThemeEditableDetail(
                    theme: theme,
                    name: nameBinding(theme),
                    appearance: appearanceBinding(theme),
                    color: { colorBinding(theme, $0) },
                    duplicate: { duplicate(theme) },
                    export: { export(theme) },
                    delete: { delete(theme) }
                )
            }
        }
    }

    // MARK: Bindings & actions

    private func nameBinding(_ theme: EditorTheme) -> Binding<String> {
        Binding(
            get: { theme.name },
            set: { var t = theme; t.name = $0; persist(t) }
        )
    }

    /// Binds the theme's appearance preference to a segmented control: `nil`
    /// follows the system, `0` forces light, `1` forces dark.
    private func appearanceBinding(_ theme: EditorTheme) -> Binding<Int?> {
        Binding(
            get: { theme.prefersDarkAppearance.map { $0 ? 1 : 0 } },
            set: { newValue in
                var t = theme
                t.prefersDarkAppearance = newValue.map { $0 == 1 }
                persist(t)
                AppAppearanceMode.applyStored()
            }
        )
    }

    private func colorBinding(_ theme: EditorTheme, _ token: ThemeColorToken) -> Binding<Color> {
        Binding(
            get: { Color(nsColor: ThemePalette(theme: theme).color(token)) },
            set: { newColor in
                var t = theme
                t.setHex(ThemeColor.hex(from: NSColor(newColor)), for: token)
                persist(t)
            }
        )
    }

    private func persist(_ theme: EditorTheme) {
        do {
            try store.save(theme)
        } catch {
            presentThemeStoreWriteError(error)
            return
        }
        userThemes = store.userThemes()
        // Live-update the editor when editing the active theme.
        if theme.id == selectedThemeID { bumpSelection(theme.id) }
    }

    private func duplicate(_ theme: EditorTheme) {
        let copy = EditorTheme(
            name: "\(theme.name) Copy",
            prefersDarkAppearance: theme.prefersDarkAppearance,
            bodyFontName: theme.bodyFontName,
            codeFontName: theme.codeFontName,
            colors: theme.colors
        )
        do {
            try store.save(copy)
        } catch {
            presentThemeStoreWriteError(error)
            return
        }
        userThemes = store.userThemes()
        editingID = copy.id
        applySelection(copy.id)
    }

    /// Surfaces a theme write failure (e.g. a corrupt store the write refused
    /// to overwrite) instead of letting it pass silently.
    private func presentThemeStoreWriteError(_ error: Error) {
        AlertPresenter.presentError(error, messageOverride: L("Could not save theme"))
    }

    /// Exports a theme to a user-chosen `.json` file.
    private func export(_ theme: EditorTheme) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "\(theme.name).json"
        panel.title = L("Export Theme")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try store.exportData(for: theme).write(to: url)
        } catch {
            AlertPresenter.presentError(error, messageOverride: L("Could not export theme"))
        }
    }

    /// Imports a theme from a user-chosen `.json` file as a new user theme and
    /// selects it. A theme file can be hand-written or generated by any tool.
    private func importTheme() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.title = L("Import Theme")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try store.importTheme(from: try Data(contentsOf: url))
            userThemes = store.userThemes()
            editingID = imported.id
            applySelection(imported.id)
        } catch {
            AlertPresenter.presentError(
                error,
                messageOverride: L("Could not import theme"),
                informativeOverride: String(
                    format: L("“%@” is not a valid theme file (expected JSON with a name and colors). %@"),
                    url.lastPathComponent,
                    error.localizedDescription
                )
            )
        }
    }

    private func delete(_ theme: EditorTheme) {
        do {
            try store.delete(id: theme.id)
        } catch {
            presentThemeStoreWriteError(error)
            return
        }
        userThemes = store.userThemes()
        editingID = nil
        if selectedThemeID == theme.id {
            selectedID = "" // back to System
            // Re-pin the app appearance: the deleted theme may have forced
            // light/dark chrome, and System declares no preference. The mounted
            // editor re-applies on its own, but the Settings window can be the
            // only one open (e.g. over the Welcome screen), so apply here too.
            AppAppearanceMode.applyStored()
        }
    }

    private func applySelection(_ id: UUID? = nil) {
        let target = id ?? editingID ?? selectedThemeID
        selectedID = target.uuidString
        // The newly selected theme may force a different light/dark chrome;
        // apply it here so selecting a theme works even with no editor open.
        AppAppearanceMode.applyStored()
    }

    /// Re-assigns the same selection so the editor (keyed on the id string)
    /// re-reads the freshly saved theme colors.
    private func bumpSelection(_ id: UUID) {
        selectedID = ""
        DispatchQueue.main.async { selectedID = id.uuidString }
    }
}

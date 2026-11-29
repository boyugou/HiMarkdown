import SwiftUI

/// Root of the Settings/Preferences scene, presented by `Settings { ... }` in
/// the app entry. Each tab is a dedicated view backed by `@AppStorage` keys
/// declared on `EditorPreferences`.
struct SettingsView: View {
    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label(L("General"), systemImage: "gearshape") }

            EditorSettingsView()
                .tabItem { Label(L("Editor"), systemImage: "text.alignleft") }

            MarkdownSettingsView()
                .tabItem { Label(L("Markdown"), systemImage: "number") }

            AppearanceSettingsView()
                .tabItem { Label(L("Appearance"), systemImage: "paintpalette") }

            ThemeSettingsView()
                .tabItem { Label(L("Themes"), systemImage: "swatchpalette") }
        }
        // Sized to the widest/tallest tab (Themes) so switching tabs never
        // resizes the Settings window. A fixed-size preferences window matches
        // the platform convention and avoids the jarring jump a per-tab minimum
        // would otherwise cause.
        .frame(minWidth: 680, minHeight: 460)
    }
}

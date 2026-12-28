import AppKit
import MarkdownRender
import SwiftUI

/// A short page in a theme, drawn by the editor itself so that it shows what a
/// document will look like.
struct ThemeSample: View {
    let theme: EditorTheme

    @AppStorage(EditorPreferences.fontFamilyKey)
    private var fontFamily = EditorPreferences.defaultFontFamily
    @AppStorage(EditorPreferences.codeFontFamilyKey)
    private var codeFontFamily = EditorPreferences.defaultCodeFontFamily
    @AppStorage(EditorPreferences.codeBlockThemeKey)
    private var codeBlockTheme = EditorPreferences.defaultCodeBlockTheme
    @Environment(\.colorScheme) private var windowColorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let settings = settings
        ThemeSamplePage(settings: settings, text: Self.text)
            .background(Color(nsColor: settings.palette.color(.background)))
            // A theme made for one appearance looks wrong in the other. The
            // window follows the theme in use, which need not be this one.
            .environment(\.colorScheme, theme.prefersDarkAppearance.map { $0 ? .dark : .light } ?? windowColorScheme)
    }

    private var settings: EditorRenderSettings {
        EditorPreferences.settings(
            fontSize: 14,
            lineHeight: EditorPreferences.defaultLineHeight,
            codeBlockTheme: CodeBlockTheme(rawValue: codeBlockTheme) ?? .auto,
            fontFamily: fontFamily.isEmpty ? theme.bodyFontName ?? "" : fontFamily,
            codeFontFamily: codeFontFamily.isEmpty ? theme.codeFontName ?? "" : codeFontFamily,
            palette: ThemePalette(theme: theme, contrastBoost: contrast == .increased)
        )
    }

    /// One short example of everything that a theme gives a color.
    static var text: String {
        """
        ## \(L("Morning walk"))

        \(L("The tide **turned** at nine. The [map](https://example.com) shows ==three boats== and `two buoys`."))

        > \(L("The harbor is quietest before the first ferry."))

        - [x] \(L("Pack the binoculars"))
        - [ ] \(L("Write down the times"))

        ```swift
        // Counts the boats.
        let count: Int = 3
        print("Boats:", count)
        ```
        """
    }
}

private struct ThemeSamplePage: NSViewRepresentable {
    let settings: EditorRenderSettings
    let text: String

    func makeNSView(context: Context) -> MarkdownTextViewContainer {
        let view = MarkdownTextViewContainer()
        view.textView.isEditable = false
        view.textView.isSelectable = false
        view.textView.setAccessibilityLabel(L("Theme sample"))
        view.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: EditorPreferences.defaultEditorWidth, centersTextColumn: false, usesFullWidth: true
        ))
        updateNSView(view, context: context)
        view.updateTextAwaitingFirstLayout(text)
        return view
    }

    func updateNSView(_ view: MarkdownTextViewContainer, context: Context) {
        view.appearance = NSAppearance(named: context.environment.colorScheme == .dark ? .darkAqua : .aqua)
        view.renderSettings = settings
    }
}

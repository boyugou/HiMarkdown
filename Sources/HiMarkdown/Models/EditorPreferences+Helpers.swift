import EditorKit
import Foundation

extension EditorPreferences {
    static func currentMarkdownSyntax(in defaults: UserDefaults = .standard) -> MarkdownSyntaxOptions {
        func value(_ key: String, fallback: Bool) -> Bool {
            defaults.object(forKey: key) as? Bool ?? fallback
        }
        return MarkdownSyntaxOptions(
            subscriptText: value(markdownSubscriptKey, fallback: defaultMarkdownSubscript),
            superscript: value(markdownSuperscriptKey, fallback: defaultMarkdownSuperscript),
            highlight: value(markdownHighlightKey, fallback: defaultMarkdownHighlight),
            inlineMath: value(markdownInlineMathKey, fallback: defaultMarkdownInlineMath),
            footnotes: value(markdownFootnotesKey, fallback: defaultMarkdownFootnotes),
            autolinks: value(markdownAutolinksKey, fallback: defaultMarkdownAutolinks),
            latexMathDelimiters: value(markdownLatexMathDelimitersKey, fallback: defaultMarkdownLatexMathDelimiters)
        )
    }

    /// The current custom export CSS, read from the given defaults.
    static func customExportCSS(in defaults: UserDefaults = .standard) -> String {
        defaults.string(forKey: customExportCSSKey) ?? defaultCustomExportCSS
    }

    /// Whether HTML/PDF export should reflect the current editor theme's colors.
    static func exportMatchesEditorAppearance(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: exportMatchesEditorAppearanceKey) as? Bool ?? defaultExportMatchesEditorAppearance
    }

    /// The configured image-assets folder name, sanitized to a single safe path
    /// component. Falls back to ``defaultImageAssetsFolderName`` when unset,
    /// empty, or containing a path separator / `.` / `..` (which would escape or
    /// alias the document folder).
    static func imageAssetsFolderName() -> String {
        sanitizedImageAssetsFolderName(UserDefaults.standard.string(forKey: imageAssetsFolderNameKey))
    }

    /// The configured behavior for a dropped/inserted image file. Falls back to
    /// ``defaultImageInsertBehavior`` (copy to the assets folder) when unset or
    /// holding an unrecognized value.
    static func imageInsertBehavior(in defaults: UserDefaults = .standard) -> ImageInsertBehavior {
        defaults.string(forKey: imageInsertBehaviorKey)
            .flatMap(ImageInsertBehavior.init(rawValue:)) ?? defaultImageInsertBehavior
    }

    static func movedLinksPolicy(in defaults: UserDefaults = .standard) -> MovedLinksPolicy {
        defaults.string(forKey: movedLinksPolicyKey)
            .flatMap(MovedLinksPolicy.init(rawValue:)) ?? defaultMovedLinksPolicy
    }

    /// Whether gesture zoom is enabled: a trackpad pinch magnifies the canvas and
    /// ⌘ + mouse-wheel zooms the editor font size.
    static func gestureZoom(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: gestureZoomKey) as? Bool ?? defaultGestureZoom
    }

    /// Whether to reveal an exported file in Finder when the export finishes.
    static func revealExportedFile(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: revealExportedFileKey) as? Bool ?? defaultRevealExportedFile
    }

    /// The folder policy used when presenting export save panels.
    static func exportDefaultFolder(in defaults: UserDefaults = .standard) -> ExportDefaultFolder {
        defaults.string(forKey: exportDefaultFolderKey)
            .flatMap(ExportDefaultFolder.init(rawValue:)) ?? defaultExportDefaultFolder
    }

    /// Whether closing the last window quits the app.
    static func quitWhenLastWindowClosed(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: quitWhenLastWindowClosedKey) as? Bool ?? defaultQuitWhenLastWindowClosed
    }

    /// Whether typing a bracket/quote/Markdown delimiter auto-inserts its pair.
    static func autoPairDelimiters(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: autoPairDelimitersKey) as? Bool ?? defaultAutoPairDelimiters
    }

    /// Whether the emoji-shortcode completion list pops while typing `:name`.
    static func emojiAutocomplete(in defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: emojiAutocompleteKey) as? Bool ?? defaultEmojiAutocomplete
    }

    static func sanitizedImageAssetsFolderName(_ raw: String?) -> String {
        let trimmed = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("/"), trimmed != ".", trimmed != ".." else {
            return defaultImageAssetsFolderName
        }
        return trimmed
    }

    static func settings(
        fontSize: Double,
        lineHeight: Double,
        codeBlockTheme: CodeBlockTheme = .auto,
        showsCodeBlockLineNumbers: Bool = defaultCodeBlockLineNumbers,
        wrapsCodeBlockLines: Bool = defaultCodeBlockLineWrapping,
        codeBlockTabWidth: Int = defaultCodeBlockTabWidth,
        fontFamily: String = defaultFontFamily,
        codeFontFamily: String = defaultCodeFontFamily,
        palette: ThemePalette = ThemePalette(theme: .system),
        revealsSimpleBlockMarkupOnFocus: Bool = defaultRevealSimpleBlockMarkup,
        loadsRemoteImages: Bool = defaultLoadRemoteImages
    ) -> EditorRenderSettings {
        EditorRenderSettings(
            bodyFontSize: fontSize,
            lineHeightMultiple: lineHeight,
            codeBlockTheme: codeBlockTheme,
            showsCodeBlockLineNumbers: showsCodeBlockLineNumbers,
            wrapsCodeBlockLines: wrapsCodeBlockLines,
            codeBlockTabWidth: codeBlockTabWidth,
            bodyFontName: fontFamily,
            codeFontName: codeFontFamily,
            palette: palette,
            revealsSimpleBlockMarkupOnFocus: revealsSimpleBlockMarkupOnFocus,
            loadsRemoteImages: loadsRemoteImages
        )
    }

    static func displayFontSize(_ value: Double) -> String {
        "\(Int(value.rounded())) pt"
    }

    static func displayLineHeight(_ value: Double) -> String {
        String(format: "%.2fx", value)
    }

    static func displayEditorWidth(_ value: Double) -> String {
        "\(Int(value.rounded())) pt"
    }

    static func sanitizedCodeBlockLanguage(_ raw: String) -> String {
        CodeFenceLanguageCompletion.sanitized(raw)
    }
}

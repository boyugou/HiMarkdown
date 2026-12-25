import EditorKit
import Foundation

/// Namespaced declarations for every persisted user preference the Settings panel exposes.
///
/// Each preference is described by a `xxxKey` (the `UserDefaults` / `@AppStorage`
/// identifier) and a `defaultXxx` value (returned when no value has been written).
/// The contract is intentionally narrow: keys are stable strings, defaults are
/// constants. Renderers and views read these via `@AppStorage(key)`; tests may
/// read or write them through an injected `UserDefaults` suite using the same
/// keys and defaults.
///
/// Resetting a tab in the Settings panel removes the keys listed by the
/// matching `xxxResetKeys` set, which restores the documented defaults on the
/// next read.
enum EditorPreferences {
    // MARK: - Editor: typography

    static let fontSizeKey = "editorFontSize"
    static let lineHeightKey = "lineHeightMultiple"

    /// Body-text font family. The empty string means "system font" (the
    /// default); any other value is a font-family name fed to
    /// `EditorRenderSettings.bodyFontName`, which falls back to the system font
    /// when the family cannot be resolved.
    static let fontFamilyKey = "hiMarkdownEditorFontFamily"
    static let defaultFontFamily = ""

    /// Code font family (fenced/indented blocks, inline code, source mode). The
    /// empty string means "monospaced system font" (the default); any other
    /// value feeds `EditorRenderSettings.codeFontName`, which falls back to the
    /// monospaced system font when the family cannot be resolved.
    static let codeFontFamilyKey = "hiMarkdownEditorCodeFontFamily"
    static let defaultCodeFontFamily = ""

    static let defaultFontSize = EditorRenderSettings.default.bodyFontSize
    static let defaultLineHeight = EditorRenderSettings.default.lineHeightMultiple

    // Single source of truth lives on EditorRenderSettings (in the renderer
    // package); referenced here so the settings UI and renderer agree.
    static let fontSizeRange = EditorRenderSettings.fontSizeRange
    static let lineHeightRange = EditorRenderSettings.lineHeightRange

    // MARK: - Editor: behavior toggles

    /// Highlights the line containing the insertion point in the editor. Off by
    /// default: a clean reading surface with no per-line chrome reads as more
    /// "invisible" WYSIWYG. Users who want the active line marked can re-enable
    /// it from View > Editor Mode or Settings.
    static let activeLineHighlightKey = "hiMarkdownActiveLineHighlight"
    static let defaultActiveLineHighlight = false

    /// Keeps the caret line vertically centered while typing.
    static let typewriterModeKey = "hiMarkdownTypewriterMode"
    static let defaultTypewriterMode = false

    /// Dims paragraphs other than the one the caret is in.
    static let focusModeKey = "hiMarkdownFocusMode"
    static let defaultFocusMode = false

    /// Renders the editor in raw source mode (no inline rendering) by default.
    static let sourceCodeModeKey = "hiMarkdownSourceCodeMode"
    static let defaultSourceCodeMode = false

    // MARK: - General

    /// Maximum text width (in points) for the centered editor column.
    static let editorWidthKey = "hiMarkdownEditorWidth"
    static let defaultEditorWidth: Double = 680
    static let editorWidthRange: ClosedRange<Double> = 480...1200

    /// Whether the editor centers its content column horizontally.
    static let centerEditorKey = "hiMarkdownCenterEditor"
    static let defaultCenterEditor = true

    /// Whether the editor uses the available window width instead of the fixed
    /// writing column width. The default stays off for comfortable long-form
    /// reading, but wide monitors can opt into a denser workspace.
    static let fullWidthEditorKey = "hiMarkdownFullWidthEditor"
    static let defaultFullWidthEditor = false

    /// Whether the document outline sidebar is visible in editor windows.
    static let outlineVisibleKey = "hiMarkdownShowOutline"
    static let defaultOutlineVisible = false

    /// Whether the outline sidebar prefixes each heading with a computed
    /// hierarchical section number (1, 1.1, …). Presentation only — the source
    /// headings are never renumbered. Off by default.
    static let outlineSectionNumberingKey = "hiMarkdownOutlineSectionNumbering"
    static let defaultOutlineSectionNumbering = false

    /// Whether the top status bar (save state, word/character counts, reading
    /// time, file path) is shown above the editor. Hidden by default to keep
    /// the editing surface immersive; toggled from the View menu.
    static let statusBarVisibleKey = "hiMarkdownShowStatusBar"
    static let defaultStatusBarVisible = false

    /// Whether straight quotes become curly quotes and `--` becomes an en dash
    /// as the user types (prose typography). Off by default so it
    /// never surprises code-oriented writing; opt in from the Edit menu.
    static let smartPunctuationKey = "hiMarkdownSmartPunctuation"
    static let defaultSmartPunctuation = false

    /// When smart punctuation is on, makes `--` convert straight to an em dash
    /// (`—`) instead of the default en dash (`–`), skipping the intermediate
    /// en-dash step. Off by default, so `--` → en dash and a third `-` upgrades
    /// to em dash; on, `--` → em dash directly. Only consulted while smart
    /// punctuation is enabled.
    static let preferEmDashesKey = "hiMarkdownPreferEmDashes"
    static let defaultPreferEmDashes = false

    /// Auto-pair brackets/quotes and Markdown delimiters (e.g. typing `(` inserts
    /// `()`, wrapping a selection). On by default; opt out for plain typing.
    static let autoPairDelimitersKey = "hiMarkdownAutoPairDelimiters"
    static let defaultAutoPairDelimiters = true

    /// Pop the emoji-shortcode completion list while typing a `:name` token.
    static let emojiAutocompleteKey = "hiMarkdownEmojiAutocomplete"
    static let defaultEmojiAutocomplete = true

    /// Reveal the markup of simple blocks (heading `#`, list markers) while the
    /// caret is on the line, for in-place source editing. Off by default — the
    /// rendered glyph is the identity and focus stays clean.
    static let revealSimpleBlockMarkupKey = "hiMarkdownRevealSimpleBlockMarkup"
    static let defaultRevealSimpleBlockMarkup = false

    /// When true, Command-C copies the rendered plain-text form of the selection
    /// instead of the underlying Markdown source. Off by default so editor-to-
    /// editor copies remain lossless unless the user opts into reader-facing text.
    static let copyPlainTextByDefaultKey = "hiMarkdownCopyPlainTextByDefault"
    static let defaultCopyPlainTextByDefault = false

    /// When true, dirty untitled documents receive an app-managed autosave `.md` destination.
    static let saveUntitledByDefaultKey = "hiMarkdownSaveUntitledByDefault"
    static let defaultSaveUntitledByDefault = false

    /// When true, the most recently open document is reopened on launch.
    static let restoreLastDocumentKey = "hiMarkdownRestoreLastDocument"
    static let defaultRestoreLastDocument = true

    /// When true, closing the last window quits the app (Windows-like). Off by
    /// default to match the macOS convention of staying running with no windows.
    static let quitWhenLastWindowClosedKey = "hiMarkdownQuitWhenLastWindowClosed"
    static let defaultQuitWhenLastWindowClosed = false

    /// Reveal an exported file in Finder once the export finishes.
    static let revealExportedFileKey = "hiMarkdownRevealExportedFile"
    static let defaultRevealExportedFile = false

    /// Allow gesture zoom: a trackpad pinch magnifies the canvas (smooth scale,
    /// no reflow) and ⌘ + mouse-wheel zooms the editor font size. On by default;
    /// turn off to stop accidental zoom from a trackpad gesture.
    static let gestureZoomKey = "hiMarkdownGestureZoom"
    static let defaultGestureZoom = true

    // MARK: - Markdown syntax toggles

    /// Enables `~text~` subscript parsing.
    static let markdownSubscriptKey = "hiMarkdownEnableSubscript"
    static let defaultMarkdownSubscript = true

    /// Enables `^text^` superscript parsing.
    static let markdownSuperscriptKey = "hiMarkdownEnableSuperscript"
    static let defaultMarkdownSuperscript = true

    /// Enables `==text==` highlight parsing.
    static let markdownHighlightKey = "hiMarkdownEnableHighlight"
    static let defaultMarkdownHighlight = true

    /// Enables `$...$` inline math parsing.
    static let markdownInlineMathKey = "hiMarkdownEnableInlineMath"
    static let defaultMarkdownInlineMath = true

    /// Enables `[^id]` footnote parsing.
    static let markdownFootnotesKey = "hiMarkdownEnableFootnotes"
    static let defaultMarkdownFootnotes = true

    /// Enables automatic recognition of bare URLs / `www.` links / bare emails.
    /// When off, explicit `<url>` autolinks and `[title](url)` links still work.
    static let markdownAutolinksKey = "hiMarkdownEnableAutolinks"
    static let defaultMarkdownAutolinks = true

    /// Enables LaTeX-style math delimiters `\(…\)` (inline) and `\[…\]`
    /// (display). Off by default: `\[…\]` collides with the common pattern of
    /// backslash-escaping a literal bracket (`\[draft\]`), so it is opt-in.
    static let markdownLatexMathDelimitersKey = "hiMarkdownEnableLatexMathDelimiters"
    static let defaultMarkdownLatexMathDelimiters = false

    // MARK: - Appearance

    /// App appearance override. One of `AppAppearanceMode` raw values; the
    /// default empty string resolves to `.system` (follow the OS).
    static let appearanceModeKey = "hiMarkdownAppearanceMode"
    static let defaultAppearanceMode = ""

    /// User-authored CSS appended to the default stylesheet of every HTML-based
    /// export (HTML, PDF, PNG, Print). Empty by default. Because it is appended
    /// after the built-in stylesheet, it overrides or extends any rule — the
    /// full-freedom theming path for exported/printed output.
    static let customExportCSSKey = "hiMarkdownCustomExportCSS"
    static let defaultCustomExportCSS = ""

    /// When on, HTML/PDF export reflects the current editor theme's colors
    /// (what-you-see-is-what-you-get) instead of the system-appearance default;
    /// off keeps the neutral light/system stylesheet (e.g. for printing).
    static let exportMatchesEditorAppearanceKey = "hiMarkdownExportMatchesEditorAppearance"
    static let defaultExportMatchesEditorAppearance = true

    /// Code block theme selector. One of `CodeBlockTheme` raw values.
    static let codeBlockThemeKey = "hiMarkdownCodeBlockTheme"
    static let defaultCodeBlockTheme: String = CodeBlockTheme.auto.rawValue

    /// Draws non-editable line numbers in code block gutters.
    static let codeBlockLineNumbersKey = "hiMarkdownCodeBlockLineNumbers"
    static let defaultCodeBlockLineNumbers = true

    /// Wraps long code block lines inside the editor column instead of clipping them.
    static let codeBlockLineWrappingKey = "hiMarkdownCodeBlockLineWrapping"
    static let defaultCodeBlockLineWrapping = true

    /// How many spaces a literal tab renders as inside a code block (the visual
    /// tab stop). Source bytes are untouched — only the on-screen tab width
    /// changes. Clamped to a sane range when applied.
    static let codeBlockTabWidthKey = "hiMarkdownCodeBlockTabWidth"
    static let defaultCodeBlockTabWidth = 4
    static let codeBlockTabWidthRange = EditorRenderSettings.codeBlockTabWidthRange

    /// Language identifier applied to code blocks inserted from app commands.
    /// Empty means plain fences. The value is sanitized before use so stale or
    /// hand-edited defaults cannot inject whitespace into the fence info string.
    static let defaultCodeBlockLanguageKey = "hiMarkdownDefaultCodeBlockLanguage"
    static let defaultCodeBlockLanguage = ""

    /// Folder-browser sort order — a `WorkspaceFolderSort` raw value. Unset
    /// resolves to name-ascending (Finder-style natural order).
    static let workspaceFolderSortKey = "hiMarkdownWorkspaceFolderSort"

    /// Folder-browser layout — `"tree"` (nested, default) or `"flat"` (a single
    /// flat list of every Markdown file). Unset resolves to the tree.
    static let workspaceFolderBrowserModeKey = "hiMarkdownWorkspaceFolderBrowserMode"

    /// Sibling folder name into which dragged/pasted images are copied
    /// (relative to the document). Defaults to `assets`.
    static let imageAssetsFolderNameKey = "hiMarkdownImageAssetsFolderName"
    static let defaultImageAssetsFolderName = "assets"

    /// What happens to a dropped/inserted image file (copy to assets, copy next
    /// to the document, reference in place, or embed inline as base64).
    static let imageInsertBehaviorKey = "hiMarkdownImageInsertBehavior"
    static let defaultImageInsertBehavior = ImageInsertBehavior.copyToAssetsFolder

    static let movedLinksPolicyKey = "hiMarkdownMovedLinksPolicy"
    static let defaultMovedLinksPolicy = MovedLinksPolicy.ask

    /// Whether `http`/`https` image references are fetched and rendered inline.
    /// On by default so documents look complete out of the box; the matching
    /// Settings toggle explains the privacy trade-off (each fetch contacts the
    /// image's host). When off, remote URLs stay as source text and no network
    /// request is made. Local-file and `data:` images are unaffected either way.
    static let loadRemoteImagesKey = "hiMarkdownLoadRemoteImages"
    static let defaultLoadRemoteImages = true

    // Reset key groups and `resetKeys(_:in:)` live in
    // `EditorPreferences+ResetKeys.swift`.
}

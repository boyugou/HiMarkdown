import Foundation

/// The per-Settings-tab "Reset to Defaults" key groups, and the helper that
/// clears them. Each `xxxResetKeys` set lists exactly the defaults keys the
/// matching tab owns, so removing them restores the documented default values.
extension EditorPreferences {
    /// Keys reset by the General tab's "Reset to Defaults" button.
    static let generalResetKeys: [String] = [
        editorWidthKey,
        centerEditorKey,
        fullWidthEditorKey,
        outlineVisibleKey,
        outlineSectionNumberingKey,
        saveUntitledByDefaultKey,
        newFileDefaultFolderPathKey,
        restoreLastDocumentKey,
        quitWhenLastWindowClosedKey,
        movedLinksPolicyKey,
        imageAssetsFolderNameKey,
        imageInsertBehaviorKey,
        loadRemoteImagesKey,
    ]

    /// Keys reset by the Editor tab's "Reset to Defaults" button.
    static let editorResetKeys: [String] = [
        fontSizeKey,
        fontFamilyKey,
        codeFontFamilyKey,
        lineHeightKey,
        activeLineHighlightKey,
        typewriterModeKey,
        focusModeKey,
        sourceCodeModeKey,
        autoPairDelimitersKey,
        emojiAutocompleteKey,
        revealSimpleBlockMarkupKey,
        copyPlainTextByDefaultKey,
        smartPunctuationKey,
        preferEmDashesKey,
    ]

    /// Keys reset by the Markdown tab's "Reset to Defaults" button.
    static let markdownResetKeys: [String] = [
        markdownSubscriptKey,
        markdownSuperscriptKey,
        markdownHighlightKey,
        markdownInlineMathKey,
        markdownFootnotesKey,
        markdownAutolinksKey,
        markdownLatexMathDelimitersKey,
    ]

    /// Keys reset by the Appearance tab's "Reset to Defaults" button.
    static let appearanceResetKeys: [String] = [
        appearanceModeKey,
        codeBlockThemeKey,
        codeBlockLineNumbersKey,
        codeBlockLineWrappingKey,
        codeBlockTabWidthKey,
        defaultCodeBlockLanguageKey,
        exportMatchesEditorAppearanceKey,
        revealExportedFileKey,
        exportDefaultFolderKey,
        gestureZoomKey,
    ]

    /// Removes the given keys from `defaults`, causing reads to fall back to
    /// the documented default values. Used by the Settings panel's per-tab
    /// "Reset to Defaults" buttons and exercised directly in tests.
    static func resetKeys(_ keys: [String], in defaults: UserDefaults = .standard) {
        for key in keys {
            defaults.removeObject(forKey: key)
        }
    }
}

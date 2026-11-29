import AppKit

extension MarkdownTextViewContainer {
    /// Tints the caret and selection from the theme palette so they stay
    /// legible and on-key under a forced-appearance theme (e.g. a light theme
    /// used on a dark system), where the default system accent can clash with
    /// the themed canvas. The selection uses the accent at low alpha for a
    /// tinted band that keeps the selected text readable.
    func applyThemedTextViewColors() {
        let palette = renderSettings.palette
        textView.insertionPointColor = palette.color(.accent)
        textView.selectedTextAttributes = [
            .backgroundColor: palette.color(.accent).withAlphaComponent(0.25)
        ]
    }
}

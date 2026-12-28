import SwiftUI

/// Markdown preferences: toggles for optional syntax extensions (subscript,
/// superscript, highlight, inline math, footnotes, LaTeX math delimiters).
/// These persist via `@AppStorage` and feed the active editor's
/// parser/rendering options.
struct MarkdownSettingsView: View {
    @AppStorage(EditorPreferences.markdownSubscriptKey)
    private var enableSubscript = EditorPreferences.defaultMarkdownSubscript
    @AppStorage(EditorPreferences.markdownSuperscriptKey)
    private var enableSuperscript = EditorPreferences.defaultMarkdownSuperscript
    @AppStorage(EditorPreferences.markdownHighlightKey)
    private var enableHighlight = EditorPreferences.defaultMarkdownHighlight
    @AppStorage(EditorPreferences.markdownInlineMathKey)
    private var enableInlineMath = EditorPreferences.defaultMarkdownInlineMath
    @AppStorage(EditorPreferences.markdownFootnotesKey)
    private var enableFootnotes = EditorPreferences.defaultMarkdownFootnotes
    @AppStorage(EditorPreferences.markdownAutolinksKey)
    private var enableAutolinks = EditorPreferences.defaultMarkdownAutolinks
    @AppStorage(EditorPreferences.markdownLatexMathDelimitersKey)
    private var enableLatexMathDelimiters =
        EditorPreferences.defaultMarkdownLatexMathDelimiters

    var body: some View {
        Form {
            Section(L("Optional Syntax")) {
                Toggle(L("Subscript (~text~)"), isOn: $enableSubscript)
                Toggle(L("Superscript (^text^)"), isOn: $enableSuperscript)
                Toggle(L("Highlight (==text==)"), isOn: $enableHighlight)
                Toggle(L("Inline math ($...$)"), isOn: $enableInlineMath)
                Toggle(L("Footnotes ([^id])"), isOn: $enableFootnotes)
                Toggle(L("Detect bare URLs and emails"), isOn: $enableAutolinks)
                Toggle(L(#"LaTeX math delimiters (\(…\), \[…\])"#), isOn: $enableLatexMathDelimiters)
                Text(
                    L(
                        #"Treats \(…\) as inline and \[…\] as display math. Off by default because \[…\] also escapes a literal bracket."#
                    )
                )
                .font(.caption).foregroundStyle(.secondary)
            }

            SettingsResetSection(
                confirmationTitle: "Reset Markdown settings to their defaults?",
                footer: "When an option is off, its syntax shows as plain text in every document. Your files stay as they are."
            ) {
                EditorPreferences.resetKeys(EditorPreferences.markdownResetKeys)
                enableSubscript = EditorPreferences.defaultMarkdownSubscript
                enableSuperscript = EditorPreferences.defaultMarkdownSuperscript
                enableHighlight = EditorPreferences.defaultMarkdownHighlight
                enableInlineMath = EditorPreferences.defaultMarkdownInlineMath
                enableFootnotes = EditorPreferences.defaultMarkdownFootnotes
                enableAutolinks = EditorPreferences.defaultMarkdownAutolinks
                enableLatexMathDelimiters = EditorPreferences.defaultMarkdownLatexMathDelimiters
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480)
        .padding()
    }
}

import AppKit
import SwiftUI

struct EditorSettingsView: View {
    @AppStorage(EditorPreferences.fontSizeKey)
    private var editorFontSize = EditorPreferences.defaultFontSize
    @AppStorage(EditorPreferences.fontFamilyKey)
    private var editorFontFamily = EditorPreferences.defaultFontFamily
    @AppStorage(EditorPreferences.codeFontFamilyKey)
    private var editorCodeFontFamily = EditorPreferences.defaultCodeFontFamily
    @AppStorage(EditorPreferences.lineHeightKey)
    private var lineHeightMultiple = EditorPreferences.defaultLineHeight

    private let fontFamilies = NSFontManager.shared.availableFontFamilies.sorted()
    private let monospaceFontFamilies = NSFontManager.shared.availableFontFamilies
        .filter { NSFont(name: $0, size: 12)?.isFixedPitch == true }
        .sorted()
    @AppStorage(EditorPreferences.activeLineHighlightKey)
    private var activeLineHighlight = EditorPreferences.defaultActiveLineHighlight
    @AppStorage(EditorPreferences.typewriterModeKey)
    private var typewriterMode = EditorPreferences.defaultTypewriterMode
    @AppStorage(EditorPreferences.focusModeKey)
    private var focusMode = EditorPreferences.defaultFocusMode
    @AppStorage(EditorPreferences.sourceCodeModeKey)
    private var sourceCodeMode = EditorPreferences.defaultSourceCodeMode
    @AppStorage(EditorPreferences.autoPairDelimitersKey)
    private var autoPairDelimiters = EditorPreferences.defaultAutoPairDelimiters
    @AppStorage(EditorPreferences.emojiAutocompleteKey)
    private var emojiAutocomplete = EditorPreferences.defaultEmojiAutocomplete
    @AppStorage(EditorPreferences.revealSimpleBlockMarkupKey)
    private var revealSimpleBlockMarkup = EditorPreferences.defaultRevealSimpleBlockMarkup
    @AppStorage(EditorPreferences.copyPlainTextByDefaultKey)
    private var copyPlainTextByDefault = EditorPreferences.defaultCopyPlainTextByDefault
    @AppStorage(EditorPreferences.smartPunctuationKey)
    private var smartPunctuation = EditorPreferences.defaultSmartPunctuation
    @AppStorage(EditorPreferences.preferEmDashesKey)
    private var preferEmDashes = EditorPreferences.defaultPreferEmDashes

    var body: some View {
        Form {
            Section(L("Typography")) {
                Picker(L("Font"), selection: $editorFontFamily) {
                    Text(L("System Default")).tag("")
                    Divider()
                    ForEach(fontFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }

                Picker(L("Code Font"), selection: $editorCodeFontFamily) {
                    Text(L("System Monospace")).tag("")
                    Divider()
                    ForEach(monospaceFontFamilies, id: \.self) { family in
                        Text(family).tag(family)
                    }
                }

                sliderRow(
                    L("Font Size"),
                    value: $editorFontSize,
                    range: EditorPreferences.fontSizeRange,
                    step: 1,
                    display: EditorPreferences.displayFontSize(editorFontSize)
                )

                sliderRow(
                    L("Line Height"),
                    value: $lineHeightMultiple,
                    range: EditorPreferences.lineHeightRange,
                    step: 0.02,
                    display: EditorPreferences.displayLineHeight(lineHeightMultiple)
                )
            }

            EditorBehaviorSettingsSection(
                activeLineHighlight: $activeLineHighlight,
                typewriterMode: $typewriterMode,
                focusMode: $focusMode,
                sourceCodeMode: $sourceCodeMode,
                autoPairDelimiters: $autoPairDelimiters,
                emojiAutocomplete: $emojiAutocomplete,
                revealSimpleBlockMarkup: $revealSimpleBlockMarkup,
                copyPlainTextByDefault: $copyPlainTextByDefault,
                smartPunctuation: $smartPunctuation,
                preferEmDashes: $preferEmDashes
            )

            SettingsResetSection(
                confirmationTitle: "Reset Editor settings to their defaults?"
            ) {
                EditorPreferences.resetKeys(EditorPreferences.editorResetKeys)
                editorFontSize = EditorPreferences.defaultFontSize
                editorFontFamily = EditorPreferences.defaultFontFamily
                editorCodeFontFamily = EditorPreferences.defaultCodeFontFamily
                lineHeightMultiple = EditorPreferences.defaultLineHeight
                activeLineHighlight = EditorPreferences.defaultActiveLineHighlight
                typewriterMode = EditorPreferences.defaultTypewriterMode
                focusMode = EditorPreferences.defaultFocusMode
                sourceCodeMode = EditorPreferences.defaultSourceCodeMode
                autoPairDelimiters = EditorPreferences.defaultAutoPairDelimiters
                emojiAutocomplete = EditorPreferences.defaultEmojiAutocomplete
                revealSimpleBlockMarkup = EditorPreferences.defaultRevealSimpleBlockMarkup
                copyPlainTextByDefault = EditorPreferences.defaultCopyPlainTextByDefault
                smartPunctuation = EditorPreferences.defaultSmartPunctuation
                preferEmDashes = EditorPreferences.defaultPreferEmDashes
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480)
        .padding()
    }

    private func sliderRow(
        _ label: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        display: String
    ) -> some View {
        LabeledContent(label) {
            HStack {
                Slider(value: value, in: range, step: step).frame(width: 220)
                Text(display)
                    .monospacedDigit()
                    .frame(minWidth: 56, alignment: .trailing)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }
}

import PlatformKit
import SwiftUI

struct EditorBehaviorSettingsSection: View {
    @Binding var activeLineHighlight: Bool
    @Binding var typewriterMode: Bool
    @Binding var focusMode: Bool
    @Binding var sourceCodeMode: Bool
    @Binding var autoPairDelimiters: Bool
    @Binding var emojiAutocomplete: Bool
    @Binding var revealSimpleBlockMarkup: Bool
    @Binding var copyPlainTextByDefault: Bool
    @Binding var smartPunctuation: Bool
    @Binding var preferEmDashes: Bool

    var body: some View {
        Section(L("Behavior")) {
            Toggle(L("Highlight active line"), isOn: $activeLineHighlight)
            Toggle(L("Typewriter mode by default"), isOn: $typewriterMode)
            Toggle(L("Focus mode by default"), isOn: $focusMode)
            Toggle(L("Open documents in source mode"), isOn: $sourceCodeMode)
            Toggle(L("Auto-pair brackets, quotes, and Markdown delimiters"), isOn: $autoPairDelimiters)
            Toggle(L("Suggest emoji while typing :shortcodes"), isOn: $emojiAutocomplete)
            Toggle(L("Reveal heading and list markup on the focused line"), isOn: $revealSimpleBlockMarkup)
            Toggle(L("Copy as Plain Text"), isOn: $copyPlainTextByDefault)
            Toggle(L("Smart Punctuation"), isOn: $smartPunctuation)
            Toggle(L("Prefer em dashes over en dashes"), isOn: $preferEmDashes)
                .disabled(!smartPunctuation)
                .padding(.leading, Spacing.xLarge)
        }
    }
}

import AppKit

/// The system's spelling and substitution options. `NSTextView` keeps them for
/// each view, so a choice was gone with the tab and no menu could show it. They
/// are preferences of the app here, and every editor takes them from there.
enum EditorTextCheckingOption: String, CaseIterable {
    case checkSpelling
    case checkGrammar
    case correctSpelling
    case smartCopyPaste
    case smartQuotes
    case smartDashes
    case smartLinks
    case textReplacement

    var preferenceKey: String {
        "hiMarkdown" + rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }

    /// The other options change what was typed, which a person has to ask for.
    var defaultValue: Bool {
        self == .checkSpelling || self == .smartCopyPaste
    }

    @MainActor
    private var property: ReferenceWritableKeyPath<NSTextView, Bool> {
        switch self {
        case .checkSpelling: \.isContinuousSpellCheckingEnabled
        case .checkGrammar: \.isGrammarCheckingEnabled
        case .correctSpelling: \.isAutomaticSpellingCorrectionEnabled
        case .smartCopyPaste: \.smartInsertDeleteEnabled
        case .smartQuotes: \.isAutomaticQuoteSubstitutionEnabled
        case .smartDashes: \.isAutomaticDashSubstitutionEnabled
        case .smartLinks: \.isAutomaticLinkDetectionEnabled
        case .textReplacement: \.isAutomaticTextReplacementEnabled
        }
    }

    @MainActor
    static func apply(to textView: NSTextView, from defaults: UserDefaults = .standard) {
        for option in allCases {
            let isOn = EditorBehaviorPreferenceToggle.Target.textChecking(option).value(in: defaults)
            // Turning spelling on again checks the whole visible text again.
            if textView[keyPath: option.property] != isOn { textView[keyPath: option.property] = isOn }
        }
    }
}

/// The text view's own actions, sent by its context menu and the Substitutions
/// panel, change the preference, so that every place shows the same state.
extension MarkdownTextView {
    override func toggleContinuousSpellChecking(_ sender: Any?) { toggle(.checkSpelling) }
    override func toggleGrammarChecking(_ sender: Any?) { toggle(.checkGrammar) }
    override func toggleAutomaticSpellingCorrection(_ sender: Any?) { toggle(.correctSpelling) }
    override func toggleSmartInsertDelete(_ sender: Any?) { toggle(.smartCopyPaste) }
    override func toggleAutomaticQuoteSubstitution(_ sender: Any?) { toggle(.smartQuotes) }
    override func toggleAutomaticDashSubstitution(_ sender: Any?) { toggle(.smartDashes) }
    override func toggleAutomaticLinkDetection(_ sender: Any?) { toggle(.smartLinks) }
    override func toggleAutomaticTextReplacement(_ sender: Any?) { toggle(.textReplacement) }

    private func toggle(_ option: EditorTextCheckingOption) {
        EditorBehaviorPreferenceToggle.toggle(.textChecking(option))
    }
}

extension MarkdownTextViewContainer {
    @objc func applyTextCheckingOptions() {
        EditorTextCheckingOption.apply(to: textView)
    }
}

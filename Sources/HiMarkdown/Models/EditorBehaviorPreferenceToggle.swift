import Foundation

/// The yes-or-no preferences that a menu item shows with a checkmark.
enum EditorBehaviorPreferenceToggle {
    enum Target: Equatable {
        case sourceCodeMode
        case typewriterMode
        case focusMode
        case activeLineHighlight
        case codeBlockLineNumbers
        case codeBlockLineWrapping
        case textChecking(EditorTextCheckingOption)

        var key: String {
            switch self {
            case .sourceCodeMode: EditorPreferences.sourceCodeModeKey
            case .typewriterMode: EditorPreferences.typewriterModeKey
            case .focusMode: EditorPreferences.focusModeKey
            case .activeLineHighlight: EditorPreferences.activeLineHighlightKey
            case .codeBlockLineNumbers: EditorPreferences.codeBlockLineNumbersKey
            case .codeBlockLineWrapping: EditorPreferences.codeBlockLineWrappingKey
            case .textChecking(let option): option.preferenceKey
            }
        }

        var defaultValue: Bool {
            switch self {
            case .sourceCodeMode: EditorPreferences.defaultSourceCodeMode
            case .typewriterMode: EditorPreferences.defaultTypewriterMode
            case .focusMode: EditorPreferences.defaultFocusMode
            case .activeLineHighlight: EditorPreferences.defaultActiveLineHighlight
            case .codeBlockLineNumbers: EditorPreferences.defaultCodeBlockLineNumbers
            case .codeBlockLineWrapping: EditorPreferences.defaultCodeBlockLineWrapping
            case .textChecking(let option): option.defaultValue
            }
        }

        func value(in defaults: UserDefaults = .standard) -> Bool {
            defaults.object(forKey: key) as? Bool ?? defaultValue
        }
    }

    static func toggle(_ target: Target, in defaults: UserDefaults = .standard) {
        set(target, to: !target.value(in: defaults), in: defaults)
    }

    static func set(_ target: Target, to value: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(value, forKey: target.key)
        if case .textChecking = target {
            NotificationCenter.default.post(name: .hiMarkdownTextCheckingChanged, object: nil)
        }
    }
}

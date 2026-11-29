import Foundation

enum EditorBehaviorPreferenceToggle {
    enum Target {
        case sourceCodeMode
        case typewriterMode
        case focusMode
        case activeLineHighlight
        case codeBlockLineNumbers
        case codeBlockLineWrapping
    }

    static func toggle(_ target: Target, in defaults: UserDefaults = .standard) {
        let key: String
        let defaultValue: Bool

        switch target {
        case .sourceCodeMode:
            key = EditorPreferences.sourceCodeModeKey
            defaultValue = EditorPreferences.defaultSourceCodeMode
        case .typewriterMode:
            key = EditorPreferences.typewriterModeKey
            defaultValue = EditorPreferences.defaultTypewriterMode
        case .focusMode:
            key = EditorPreferences.focusModeKey
            defaultValue = EditorPreferences.defaultFocusMode
        case .activeLineHighlight:
            key = EditorPreferences.activeLineHighlightKey
            defaultValue = EditorPreferences.defaultActiveLineHighlight
        case .codeBlockLineNumbers:
            key = EditorPreferences.codeBlockLineNumbersKey
            defaultValue = EditorPreferences.defaultCodeBlockLineNumbers
        case .codeBlockLineWrapping:
            key = EditorPreferences.codeBlockLineWrappingKey
            defaultValue = EditorPreferences.defaultCodeBlockLineWrapping
        }

        let currentValue = defaults.object(forKey: key) as? Bool ?? defaultValue
        defaults.set(!currentValue, forKey: key)
    }
}

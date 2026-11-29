import Foundation

enum EditorColumnWidthCommand {
    case narrow
    case widen
    case reset

    private static let step: Double = 40

    static func apply(_ command: EditorColumnWidthCommand, in defaults: UserDefaults = .standard) {
        let key = EditorPreferences.editorWidthKey
        switch command {
        case .narrow:
            let current = defaults.object(forKey: key) as? Double ?? EditorPreferences.defaultEditorWidth
            defaults.set(clamp(current - step), forKey: key)
        case .widen:
            let current = defaults.object(forKey: key) as? Double ?? EditorPreferences.defaultEditorWidth
            defaults.set(clamp(current + step), forKey: key)
        case .reset:
            defaults.removeObject(forKey: key)
        }
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, EditorPreferences.editorWidthRange.lowerBound), EditorPreferences.editorWidthRange.upperBound)
    }
}

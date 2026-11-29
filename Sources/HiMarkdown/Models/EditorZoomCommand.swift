import Foundation

enum EditorZoomCommand {
    case zoomIn
    case zoomOut
    case actualSize

    static func apply(_ command: EditorZoomCommand, in defaults: UserDefaults = .standard) {
        let key = EditorPreferences.fontSizeKey
        switch command {
        case .zoomIn:
            let current = defaults.object(forKey: key) as? Double ?? EditorPreferences.defaultFontSize
            defaults.set(MarkdownFontZoom.stepped(current, by: 1), forKey: key)
        case .zoomOut:
            let current = defaults.object(forKey: key) as? Double ?? EditorPreferences.defaultFontSize
            defaults.set(MarkdownFontZoom.stepped(current, by: -1), forKey: key)
        case .actualSize:
            defaults.removeObject(forKey: key)
        }
    }
}

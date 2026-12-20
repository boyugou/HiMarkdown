import UIKit

extension Notification.Name {
    /// Posted when the user picks a new accent, so the browser re-tints its
    /// folder/document glyphs and selection (which resolve the accent directly).
    static let himarkdownAccentChanged = Notification.Name("himarkdown.accentChanged")
}

extension MarkdownAccent {
    static var currentColor: UIColor {
        preset(forID: EditorPreferenceStore.accentColorID).color
    }

    /// Applies the current accent to every connected scene's windows (the tint
    /// cascades to nav bars and buttons) and notifies the browsers to re-tint
    /// the glyphs they color explicitly.
    @MainActor
    static func applyToConnectedScenes() {
        let color = currentColor
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows { window.tintColor = color }
        }
        NotificationCenter.default.post(name: .himarkdownAccentChanged, object: nil)
    }
}

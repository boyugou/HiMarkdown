import UIKit

/// The brand accent resolved for surfaces that run outside the main app process
/// (the share extension), read from the App Group preference the app mirrors
/// there. Falls back to the brand teal when no choice has been mirrored yet or
/// the group is unreachable. Compiled into both targets.
///
/// The palette intentionally mirrors `MarkdownAccent.all` rather than importing
/// it: the extension should not compile the app's accent machinery
/// (`EditorPreferenceStore`, the change notification) just to tint one button.
enum SharedAccentColor {
    /// The `UserDefaults` key the app writes its chosen accent id under, in both
    /// its standard domain and the App Group suite (see `EditorPreferenceStore`).
    static let accentColorIDKey = "himarkdown.accentColorID"

    /// id -> (light 0xRRGGBB, dark 0xRRGGBB), mirroring `MarkdownAccent.all`.
    private static let palette: [String: (light: UInt32, dark: UInt32)] = [
        "teal": (0x1F6F78, 0x4CBBC8),
        "blue": (0x2B6CE6, 0x5B9BFF),
        "indigo": (0x4F46E5, 0x8983F7),
        "purple": (0x7C3AED, 0xB794F6),
        "green": (0x2E7D5B, 0x57C99A),
        "amber": (0xB45309, 0xF0A85C),
        "rose": (0xBE2E5B, 0xF2789F),
        "graphite": (0x4A5560, 0x9AA6B2)
    ]

    private static let defaultID = "teal"

    /// A dynamic color for the accent id currently mirrored into the App Group,
    /// resolving light/dark per appearance.
    static func resolved() -> UIColor {
        color(forID: mirroredAccentID())
    }

    /// The mirrored accent id, or the teal default when the group is unreachable
    /// or nothing has been mirrored.
    static func mirroredAccentID() -> String {
        UserDefaults(suiteName: ShareInboxContainer.appGroupIdentifier)?
            .string(forKey: accentColorIDKey) ?? defaultID
    }

    static func color(forID id: String) -> UIColor {
        let entry = palette[id] ?? palette[defaultID]!
        return UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? entry.dark : entry.light)
        }
    }
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}

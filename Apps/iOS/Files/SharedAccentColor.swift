import UIKit

/// The app and share extension compile the same palette. Only the app needs
/// editor preferences and scene updates.
enum SharedAccentColor {
    static let accentColorIDKey = "himarkdown.accentColorID"

    static func resolved() -> UIColor {
        let id = UserDefaults(suiteName: ShareInboxContainer.appGroupIdentifier)?
            .string(forKey: accentColorIDKey) ?? MarkdownAccent.default.id
        return MarkdownAccent.preset(forID: id).color
    }
}

/// A small palette of brand accent choices for the app chrome — the folder and
/// document glyphs, the row selection, and the tinted controls. Calm,
/// editor-appropriate hues with light/dark variants tuned for contrast on each
/// side. The default is the app icon's teal.
struct MarkdownAccent: Equatable {
    let id: String
    let name: String
    private let light: UInt32  // 0xRRGGBB
    private let dark: UInt32

    /// A dynamic color that resolves to the appropriate variant per appearance.
    var color: UIColor {
        UIColor { traits in
            UIColor(rgb: traits.userInterfaceStyle == .dark ? self.dark : self.light)
        }
    }

    static let `default` = MarkdownAccent(id: "teal", name: "Teal", light: 0x1F6F78, dark: 0x4CBBC8)
    static let all: [MarkdownAccent] = [
        .default,
        MarkdownAccent(id: "blue", name: "Blue", light: 0x2B6CE6, dark: 0x5B9BFF),
        MarkdownAccent(id: "indigo", name: "Indigo", light: 0x4F46E5, dark: 0x8983F7),
        MarkdownAccent(id: "purple", name: "Purple", light: 0x7C3AED, dark: 0xB794F6),
        MarkdownAccent(id: "green", name: "Green", light: 0x2E7D5B, dark: 0x57C99A),
        MarkdownAccent(id: "amber", name: "Amber", light: 0xB45309, dark: 0xF0A85C),
        MarkdownAccent(id: "rose", name: "Rose", light: 0xBE2E5B, dark: 0xF2789F),
        MarkdownAccent(id: "graphite", name: "Graphite", light: 0x4A5560, dark: 0x9AA6B2)
    ]

    static func preset(forID id: String) -> MarkdownAccent {
        all.first { $0.id == id } ?? .default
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

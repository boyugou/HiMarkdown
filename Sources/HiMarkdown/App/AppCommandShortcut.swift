import SwiftUI

@MainActor
struct AppCommandShortcut: Equatable {
    let key: String
    let modifiers: EventModifiers

    var description: String {
        let modifierNames: [(EventModifiers, String)] = [
            (.command, "command"),
            (.option, "option"),
            (.shift, "shift"),
            (.control, "control"),
        ]
        let prefix = modifierNames
            .filter { modifiers.contains($0.0) }
            .map(\.1)

        return (prefix + [displayKey]).joined(separator: "+")
    }

    var displayDescription: String {
        modifierGlyphs + displayGlyphKey
    }

    var keyEquivalent: KeyEquivalent {
        if key == "return" {
            return .return
        }

        return KeyEquivalent(Character(key))
    }

    private var displayKey: String {
        switch key {
        case "return":
            return "return"
        case "\u{F700}":
            return "up"
        case "\u{F701}":
            return "down"
        case "\u{F70B}":
            return "F8"
        case "\u{F70C}":
            return "F9"
        default:
            return key
        }
    }

    private var modifierGlyphs: String {
        let glyphs: [(EventModifiers, String)] = [
            (.control, "⌃"),
            (.option, "⌥"),
            (.shift, "⇧"),
            (.command, "⌘"),
        ]
        return glyphs
            .filter { modifiers.contains($0.0) }
            .map(\.1)
            .joined()
    }

    private var displayGlyphKey: String {
        switch key {
        case "return":
            return "↩"
        case "\u{F700}":
            return "↑"
        case "\u{F701}":
            return "↓"
        case "\u{F70B}":
            return "F8"
        case "\u{F70C}":
            return "F9"
        default:
            return key.count == 1 ? key.uppercased() : key
        }
    }
}

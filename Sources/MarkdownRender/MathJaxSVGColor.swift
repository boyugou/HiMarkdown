import CoreGraphics
import Foundation

/// The colors a formula can name, as MathJax passes them through.
enum MathJaxSVGColor {
    static let error = CGColor(srgbRed: 0.84, green: 0.19, blue: 0.19, alpha: 1)

    static func paint(_ value: String) -> MathJaxSVGDrawing.Paint {
        let name = value.trimmingCharacters(in: .whitespaces).lowercased()
        switch name {
        case "currentcolor": return .text
        case "none", "transparent": return .none
        default: return color(name).map { .color($0) } ?? .text
        }
    }

    private static func color(_ name: String) -> CGColor? {
        if name.hasPrefix("#") { return hex(String(name.dropFirst())) }
        if name.hasPrefix("rgb"), let open = name.firstIndex(of: "(") {
            let parts = name[name.index(after: open)...].split { $0 == "," || $0 == " " || $0 == ")" || $0 == "/" }
            let numbers = parts.compactMap { part in
                Double(part.hasSuffix("%") ? part.dropLast() : part).map { part.hasSuffix("%") ? $0 / 100 : $0 / 255 }
            }
            guard numbers.count >= 3 else { return nil }
            return CGColor(srgbRed: numbers[0], green: numbers[1], blue: numbers[2], alpha: 1)
        }
        return named[name].flatMap(hex)
    }

    private static func hex(_ digits: String) -> CGColor? {
        let full = digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : digits
        guard full.count == 6, let value = Int(full, radix: 16) else { return nil }
        return CGColor(
            srgbRed: CGFloat(value >> 16) / 255,
            green: CGFloat(value >> 8 & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }

    /// The CSS names people write in `\color`.
    private static let named: [String: String] = [
        "black": "000000", "white": "ffffff", "gray": "808080", "grey": "808080", "silver": "c0c0c0",
        "lightgray": "d3d3d3", "lightgrey": "d3d3d3", "darkgray": "a9a9a9", "darkgrey": "a9a9a9", "dimgray": "696969",
        "red": "ff0000", "darkred": "8b0000", "maroon": "800000", "crimson": "dc143c", "firebrick": "b22222",
        "tomato": "ff6347", "coral": "ff7f50", "salmon": "fa8072", "orangered": "ff4500", "brown": "a52a2a",
        "orange": "ffa500", "darkorange": "ff8c00", "gold": "ffd700", "yellow": "ffff00", "khaki": "f0e68c",
        "chocolate": "d2691e", "sienna": "a0522d", "tan": "d2b48c", "beige": "f5f5dc", "olive": "808000",
        "green": "008000", "darkgreen": "006400", "forestgreen": "228b22", "seagreen": "2e8b57", "limegreen": "32cd32",
        "lime": "00ff00", "lightgreen": "90ee90", "palegreen": "98fb98", "olivedrab": "6b8e23", "teal": "008080",
        "cyan": "00ffff", "aqua": "00ffff", "darkcyan": "008b8b", "turquoise": "40e0d0", "lightcyan": "e0ffff",
        "blue": "0000ff", "navy": "000080", "darkblue": "00008b", "mediumblue": "0000cd", "royalblue": "4169e1",
        "dodgerblue": "1e90ff", "steelblue": "4682b4", "skyblue": "87ceeb", "lightblue": "add8e6",
        "cornflowerblue": "6495ed", "slateblue": "6a5acd", "indigo": "4b0082", "purple": "800080", "violet": "ee82ee",
        "magenta": "ff00ff", "fuchsia": "ff00ff", "orchid": "da70d6", "plum": "dda0dd", "lavender": "e6e6fa",
        "pink": "ffc0cb", "hotpink": "ff69b4", "deeppink": "ff1493", "lightyellow": "ffffe0", "ivory": "fffff0"
    ]
}

import Foundation
import PlatformKit

/// What a diagram takes from the page it stands on: the colors of the theme, and the size of the
/// text. Two pages with the same look share the drawing.
public struct DiagramLook: Hashable, Sendable {
    let page: DiagramColor
    let text: DiagramColor
    /// Lines, arrows and other quiet marks.
    let line: DiagramColor
    /// The surface of a box, the one that code stands on.
    let fill: DiagramColor
    /// In points. One less than the text around the diagram, as in a table.
    let textSize: Int

    var isDark: Bool { page.luminance < 0.2 }

    /// Colors that depend on the appearance are taken for the current one.
    public init(palette: ThemePalette, bodyFontSize: Double) {
        page = DiagramColor(palette.color(.background))
        text = DiagramColor(palette.color(.text), over: page)
        line = DiagramColor(palette.color(.secondaryText), over: page)
        fill = DiagramColor(palette.color(.codeBackground), over: page)
        textSize = max(9, Int(bodyFontSize.rounded()) - 1)
    }

    private init(page: String, text: String, line: String, fill: String, textSize: Int) {
        func color(_ hex: String) -> DiagramColor { DiagramColor(ThemeColor.color(fromHex: hex) ?? .black) }
        self.page = color(page)
        self.text = color(text)
        self.line = color(line)
        self.fill = color(fill)
        self.textSize = textSize
    }

    /// Paper and web pages, with the colors of the export style sheet.
    public static let paper = DiagramLook(
        page: "#ffffff", text: "#1d1d1f", line: "#6e6e73", fill: "#f5f5f7", textSize: 15
    )
}

/// An opaque sRGB color that can be mixed without a drawing context.
struct DiagramColor: Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ color: PlatformColor, over page: DiagramColor? = nil) {
        let parts = color.srgbComponents
        let solid = DiagramColor(red: Double(parts.red), green: Double(parts.green), blue: Double(parts.blue))
        self = page.map { solid.mixed(into: $0, Double(parts.alpha)) } ?? solid
    }

    init(hex: Int) {
        self.init(
            red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255
        )
    }

    /// This color at `strength` over `other`.
    func mixed(into other: DiagramColor, _ strength: Double) -> DiagramColor {
        func mix(_ own: Double, _ other: Double) -> Double { own * strength + other * (1 - strength) }
        return DiagramColor(red: mix(red, other.red), green: mix(green, other.green), blue: mix(blue, other.blue))
    }

    var hex: String {
        let parts = [red, green, blue].map { min(255, max(0, Int(($0 * 255).rounded()))) }
        return String(format: "#%02x%02x%02x", parts[0], parts[1], parts[2])
    }

    /// Black or white, whichever is easier to read on this color.
    var readableInk: DiagramColor { luminance > 0.19 ? DiagramColor(hex: 0x1D1D1F) : DiagramColor(hex: 0xFFFFFF) }

    /// Relative luminance as the Web Content Accessibility Guidelines define it.
    var luminance: Double {
        func linear(_ part: Double) -> Double {
            part <= 0.03928 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}

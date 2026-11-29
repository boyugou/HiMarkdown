#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif
import CoreGraphics
import PlatformKit

/// Layout for the small language label drawn in a fenced code block's
/// bottom-right chrome (e.g. "SWIFT", "RUST"). Pure geometry + text so both the
/// macOS (`MarkdownTextView+CodeBlockDrawing`) and iOS
/// (`MarkdownTextView+Overlays`) panel drawers position the label identically,
/// and so the placement can be unit-tested without a live draw pass.
public enum MarkdownCodeLanguageLabelLayout {
    public static let bottomInset: CGFloat = 6
    public static let trailingInset: CGFloat = 10
    public static let minimumLeadingClearance: CGFloat = 96

    /// The chrome label font, proportional to the body size so it tracks zoom
    /// (11pt at body 17), with a small floor for legibility at tiny body sizes.
    public static func font(bodyFontSize: CGFloat) -> PlatformFont {
        PlatformFont.systemFont(ofSize: max(9, bodyFontSize - 6), weight: .semibold)
    }

    public static func labelText(for language: String?) -> String? {
        guard let language else { return nil }
        let trimmed = language.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.caseInsensitiveCompare("Math") == .orderedSame {
            return "Math"
        }
        return trimmed.uppercased()
    }

    public static func attributes(color: PlatformColor, bodyFontSize: CGFloat) -> [NSAttributedString.Key: Any] {
        [
            .font: font(bodyFontSize: bodyFontSize),
            .foregroundColor: color
        ]
    }

    /// The label's draw frame in `panelRect`, or nil when there is no label or
    /// the panel is too narrow to seat it without crowding the code
    /// (`minimumLeadingClearance`). Measured with the font only — the label
    /// color does not affect its size.
    public static func frame(for language: String?, in panelRect: CGRect, bodyFontSize: CGFloat) -> CGRect? {
        guard let label = labelText(for: language) else { return nil }
        let labelSize = (label as NSString).size(withAttributes: [.font: font(bodyFontSize: bodyFontSize)])
        let x = panelRect.maxX - labelSize.width - trailingInset
        guard x >= panelRect.minX + minimumLeadingClearance else {
            return nil
        }
        return CGRect(
            x: x,
            y: panelRect.maxY - bottomInset - labelSize.height,
            width: labelSize.width,
            height: labelSize.height
        )
    }
}

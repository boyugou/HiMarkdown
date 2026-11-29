import CoreGraphics
import PlatformKit
import MarkdownCore
import Foundation

/// Parses the pandoc-style image-size extension. In `![alt](img.png =200x100)`
/// the ` =200x100` is captured by CommonMark as the image's *title*, so the
/// size is read from there: `=WxH`, `=Wx` (width only), or `=x H` (height
/// only). Returns nil when the title is not a size spec.
public enum MarkdownImageSize {
    public static func parse(title: String?) -> (width: CGFloat?, height: CGFloat?)? {
        guard let title else { return nil }
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("=") else { return nil }
        let spec = trimmed.dropFirst()
        let parts = spec.split(separator: "x", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        let width = dimension(from: parts[0])
        let height = dimension(from: parts[1])
        // Reject a bare "=x" with neither dimension, and any non-numeric junk
        // (e.g. a real title like "x marks the spot" → parts ["", " marks…"]).
        guard width != nil || height != nil else { return nil }
        if parts[0].isEmpty == false, width == nil { return nil }
        if parts[1].isEmpty == false, height == nil { return nil }
        return (width, height)
    }

    /// A single positive, finite dimension. Only a plain ASCII decimal is
    /// accepted: `Double(_:)` alone would also parse `inf`/`nan`, a leading sign,
    /// and hex (`0x10`), which would flow into the image glyph's `CGRect` as
    /// non-finite or negative geometry and corrupt TextKit layout.
    private static func dimension(from token: Substring) -> CGFloat? {
        guard !token.isEmpty,
              token.allSatisfy({ ($0.isNumber && $0.isASCII) || $0 == "." }),
              let value = Double(token), value.isFinite, value > 0 else {
            return nil
        }
        return CGFloat(value)
    }
}

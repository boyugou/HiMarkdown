import CoreGraphics
import Foundation
import MarkdownCore
import PlatformKit

/// Parses a raw-HTML block whose meaningful content is a single `<img>` tag,
/// so the editor can render it as an actual image (with optional `width` /
/// `height`) rather than showing the raw tag. Returns `nil` for anything that
/// isn't a lone `<img>` with a `src`.
public enum MarkdownHTMLImageTag {
    public struct Parsed: Equatable {
        let src: String
        /// Where the address ends in the text of the block.
        let srcEnd: Int
        let alt: String
        let width: CGFloat?
        let height: CGFloat?
    }

    public static func parse(_ blockText: String) -> Parsed? {
        let trimmed = blockText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("<img"), let tagEnd = trimmed.firstIndex(of: ">") else {
            return nil
        }
        // Only a lone `<img>` (nothing meaningful after the tag) renders as an
        // image; a tag embedded in other markup stays raw.
        let afterTag = trimmed[trimmed.index(after: tagEnd)...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard afterTag.isEmpty else { return nil }

        guard let src = attribute("src", in: blockText), !src.value.isEmpty else { return nil }
        return Parsed(
            src: src.value,
            srcEnd: src.end,
            alt: attribute("alt", in: blockText)?.value ?? "",
            width: attribute("width", in: blockText).flatMap { numericValue($0.value) },
            height: attribute("height", in: blockText).flatMap { numericValue($0.value) }
        )
    }

    /// Value of `name="…"` or `name='…'` (case-insensitive name) and where it ends, or `nil`.
    /// The name must start at an attribute boundary so `attribute("width", …)`
    /// doesn't match the `width` inside `data-width="…"`.
    private static func attribute(_ name: String, in tag: String) -> (value: String, end: Int)? {
        let pattern = "(?<![\\w-])\(name)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = tag as NSString
        guard let match = regex.firstMatch(in: tag, range: NSRange(location: 0, length: ns.length)) else { return nil }
        for group in 1...2 where match.range(at: group).location != NSNotFound {
            let range = match.range(at: group)
            return (ns.substring(with: range), NSMaxRange(range))
        }
        return nil
    }

    /// Leading numeric portion of an attribute value (`"200"` or `"200px"` → 200).
    /// Only a plain ASCII decimal prefix is accepted and the result must be
    /// finite and positive: `Double(_:)` alone would parse `inf`, and an
    /// over-long or exponential run (`1e10`) would flow into the image glyph's
    /// `CGRect` as non-finite or absurd geometry and corrupt TextKit layout —
    /// matching `MarkdownImageSize.dimension`'s guard.
    private static func numericValue(_ value: String) -> CGFloat? {
        let digits = value.prefix { ($0.isNumber && $0.isASCII) || $0 == "." }
        guard let number = Double(digits), number.isFinite, number > 0 else { return nil }
        return CGFloat(number)
    }
}

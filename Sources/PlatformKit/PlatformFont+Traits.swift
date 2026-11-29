#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

/// Cross-platform bold/italic trait set, replacing AppKit's `NSFontTraitMask`
/// for the editor's font styling (which only ever needs bold and italic).
public struct PlatformFontTraits: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }
    public static let bold = PlatformFontTraits(rawValue: 1 << 0)
    public static let italic = PlatformFontTraits(rawValue: 1 << 1)
}

public extension PlatformFont {
    /// Returns `self` with the given trait set applied (bold and/or italic).
    func applying(_ traits: PlatformFontTraits) -> PlatformFont {
        var font = self
        if traits.contains(.bold) { font = font.addingBoldTrait() }
        if traits.contains(.italic) { font = font.addingItalicTrait() }
        return font
    }

    /// Resolves a font honoring an optional `family` name, falling back to the
    /// system font (monospaced when `monospace` is true), then applies `traits`.
    /// Replaces the renderer's `NSFontManager.font(withFamily:…)` lookup with a
    /// cross-platform path (descriptor-based on iOS).
    static func resolve(
        family: String?,
        size: CGFloat,
        weight: PlatformFont.Weight = .regular,
        traits: PlatformFontTraits = [],
        monospace: Bool = false
    ) -> PlatformFont {
        let bold = weight.rawValue >= PlatformFont.Weight.semibold.rawValue
        let base: PlatformFont
        if let family, let custom = familyFont(family, size: size, bold: bold) {
            base = custom
        } else if monospace {
            base = .monospacedSystemFont(ofSize: size, weight: weight)
        } else {
            base = .systemFont(ofSize: size, weight: weight)
        }
        return base.applying(traits)
    }

    private static func familyFont(_ family: String, size: CGFloat, bold: Bool) -> PlatformFont? {
        #if canImport(AppKit)
        return NSFontManager.shared.font(
            withFamily: family,
            traits: bold ? .boldFontMask : [],
            weight: bold ? 9 : 5,
            size: size
        )
        #else
        var descriptor = UIFontDescriptor(fontAttributes: [.family: family])
        if bold, let bolded = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitBold)) {
            descriptor = bolded
        }
        // UIFont(descriptor:size:) substitutes a system fallback for an unknown
        // family; only accept it when the family actually resolved.
        let font = UIFont(descriptor: descriptor, size: size)
        return font.familyName.caseInsensitiveCompare(family) == .orderedSame ? font : nil
        #endif
    }

    /// Returns `self` with the bold trait added, preserving size and other
    /// traits. macOS uses `NSFontManager`; iOS composes a symbolic-trait
    /// descriptor. Falls back to the original font if the trait can't be applied.
    func addingBoldTrait() -> PlatformFont {
        #if canImport(AppKit)
        return NSFontManager.shared.convert(self, toHaveTrait: .boldFontMask)
        #else
        return applyingSymbolicTraits(.traitBold)
        #endif
    }

    /// Returns `self` with the italic trait added, preserving size and other traits.
    func addingItalicTrait() -> PlatformFont {
        #if canImport(AppKit)
        return NSFontManager.shared.convert(self, toHaveTrait: .italicFontMask)
        #else
        return applyingSymbolicTraits(.traitItalic)
        #endif
    }

    #if canImport(UIKit)
    private func applyingSymbolicTraits(_ extra: UIFontDescriptor.SymbolicTraits) -> UIFont {
        let combined = fontDescriptor.symbolicTraits.union(extra)
        guard let descriptor = fontDescriptor.withSymbolicTraits(combined) else { return self }
        return UIFont(descriptor: descriptor, size: pointSize)
    }
    #endif
}

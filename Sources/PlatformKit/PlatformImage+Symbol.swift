#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics

public extension PlatformImage {
    /// A configured SF Symbol image at `pointSize` (regular weight), or nil if
    /// the symbol name is unknown. Cross-platform: `NSImage(systemSymbolName:)`
    /// on macOS, `UIImage(systemName:)` on iOS.
    static func systemSymbol(_ name: String, pointSize: CGFloat) -> PlatformImage? {
        #if canImport(AppKit)
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
        #else
        let config = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .regular)
        return UIImage(systemName: name)?.applyingSymbolConfiguration(config)
        #endif
    }
}

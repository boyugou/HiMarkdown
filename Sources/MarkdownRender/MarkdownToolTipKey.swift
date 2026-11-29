import Foundation
#if canImport(AppKit)
import AppKit
#endif

public extension NSAttributedString.Key {
    /// The tooltip attribute. macOS maps to AppKit's `.toolTip` (shown on hover);
    /// iOS has no tooltip system, so it resolves to a harmless custom key the UI
    /// ignores. Lets the renderer attach link/wikilink/hashtag tooltips uniformly.
    static var hiMarkdownToolTip: NSAttributedString.Key {
        #if canImport(AppKit)
        return .toolTip
        #else
        return NSAttributedString.Key("HiMarkdownToolTip")
        #endif
    }
}

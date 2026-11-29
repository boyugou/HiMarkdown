#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics
import Foundation

public extension PlatformImage {
    /// The image's native pixel dimensions (point size times backing scale),
    /// used to budget the image cache. On macOS the deepest representation's
    /// pixel grid is authoritative; on iOS pixels are `size * scale`.
    var pixelDimensions: CGSize {
        #if canImport(AppKit)
        for rep in representations where rep.pixelsWide > 0 && rep.pixelsHigh > 0 {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return size
        #else
        return CGSize(width: size.width * scale, height: size.height * scale)
        #endif
    }
}

#if canImport(UIKit)
public extension UIImage {
    /// Loads an image from a file URL, matching `NSImage(contentsOf:)` so call
    /// sites stay platform-agnostic. `UIImage` only exposes a path-based loader.
    convenience init?(contentsOf url: URL) {
        self.init(contentsOfFile: url.path)
    }
}
#endif

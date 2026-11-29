#if canImport(AppKit)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif
import CoreGraphics

/// Backing-scale lookup, used by the image caches to key rasters at the display
/// scale they were drawn for. macOS reads the main screen's backing scale; iOS
/// reads the main screen's scale.
public enum PlatformScreen {
    /// UIScreen.main is MainActor-isolated; rasterization callers run on the
    /// main actor in practice, so hop when off it rather than racing.
    public static var mainScale: CGFloat {
        #if canImport(AppKit)
        return NSScreen.main?.backingScaleFactor ?? 2
        #else
        if Thread.isMainThread {
            return MainActor.assumeIsolated { UIScreen.main.scale }
        }
        return DispatchQueue.main.sync {
            MainActor.assumeIsolated { UIScreen.main.scale }
        }
        #endif
    }
}

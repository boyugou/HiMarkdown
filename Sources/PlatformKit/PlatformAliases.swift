// Re-export the platform UI framework so a file that `import PlatformKit` gets
// the platform aliases AND the shared NSColor/UIColor (etc.) API — `.systemYellow`,
// `.withAlphaComponent`, font constructors — without importing AppKit/UIKit
// directly. Only the genuinely-divergent system semantics (e.g. textBackground vs
// systemBackground) need the bridge accessors in PlatformColor+Semantic.swift;
// anything still NS-only then fails to compile for iOS, which is what flags it.
#if canImport(AppKit)
@_exported import AppKit

/// The platform's color type. `NSColor` on macOS, `UIColor` on iOS/iPadOS.
public typealias PlatformColor = NSColor
/// The platform's font type. `NSFont` on macOS, `UIFont` on iOS/iPadOS.
public typealias PlatformFont = NSFont
/// The platform's image type. `NSImage` on macOS, `UIImage` on iOS/iPadOS.
public typealias PlatformImage = NSImage
/// The platform's Bezier path type. `NSBezierPath` on macOS, `UIBezierPath`
/// on iOS/iPadOS. (Their APIs differ enough that drawing code still branches;
/// the alias keeps stored-property and signature types uniform.)
public typealias PlatformBezierPath = NSBezierPath

#elseif canImport(UIKit)
@_exported import UIKit

public typealias PlatformColor = UIColor
public typealias PlatformFont = UIFont
public typealias PlatformImage = UIImage
public typealias PlatformBezierPath = UIBezierPath

#endif

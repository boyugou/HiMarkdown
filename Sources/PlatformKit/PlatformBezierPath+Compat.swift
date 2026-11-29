#if canImport(UIKit)
import UIKit

public extension UIBezierPath {
    /// AppKit-compatible spelling of `addLine(to:)`, so cross-platform drawing
    /// code can call `path.line(to:)` on both NSBezierPath and UIBezierPath.
    func line(to point: CGPoint) {
        addLine(to: point)
    }
}
#endif

#if canImport(UIKit)
public extension UIBezierPath {
    /// AppKit-compatible spelling of `addCurve(to:controlPoint1:controlPoint2:)`.
    func curve(to point: CGPoint, controlPoint1: CGPoint, controlPoint2: CGPoint) {
        addCurve(to: point, controlPoint1: controlPoint1, controlPoint2: controlPoint2)
    }
}
#endif

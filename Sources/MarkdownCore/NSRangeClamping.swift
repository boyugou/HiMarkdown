import Foundation

public extension NSRange {
    /// This range intersected with `containingRange`. A range that does not overlap it yields an
    /// empty range at the nearest boundary of `containingRange` (never a location outside it), so
    /// the result is always safe to hand to `NSString` APIs over that range.
    /// Shared by the reparse planner and the rendering pipeline's window arithmetic.
    func clamped(to containingRange: NSRange) -> NSRange {
        let containerEnd = containingRange.location + containingRange.length
        let lower = min(max(location, containingRange.location), containerEnd)
        let upper = max(lower, min(location + length, containerEnd))
        return NSRange(location: lower, length: upper - lower)
    }
}

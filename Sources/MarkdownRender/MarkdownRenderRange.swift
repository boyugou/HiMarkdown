import Foundation
import PlatformKit
import MarkdownCore

/// Range helpers used by the renderer's partial-render path. The renderer's
/// styling passes (block styles, inline styles, nested-emphasis merge, link
/// re-style, spell-check exclusions) accept an optional `restrictedTo: NSRange`
/// and skip blocks/spans that do not touch it, so a selection-only re-render
/// in a long document only re-styles the few paragraphs around the cursor.
///
/// `intersects` treats two zero-length ranges at the same location as touching
/// — a selection caret at the start of a block should still mark the block as
/// affected so its markup reveals/conceals correctly when the cursor enters.
public enum MarkdownRenderRange {
    public static func intersects(_ a: NSRange, _ b: NSRange) -> Bool {
        guard a.location != NSNotFound, b.location != NSNotFound else { return false }
        let aEnd = a.location + a.length
        let bEnd = b.location + b.length
        return a.location <= bEnd && b.location <= aEnd
    }
}

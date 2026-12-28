import Foundation
import MarkdownCore
import PlatformKit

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
    /// A list continuation takes its layout from the preceding hard break.
    /// An edit can remove that relationship, so consult the adjacent source
    /// lines even if the updated parse no longer contains a hard-break span.
    public static func paragraphsAffectedByHardBreakEdit(_ edit: NSRange, in source: NSString) -> NSRange {
        let document = NSRange(location: 0, length: source.length)
        let edited = source.paragraphRange(for: edit.clamped(to: document))
        var start = edited.location
        var end = NSMaxRange(edited)
        if end < source.length {
            let next = source.character(at: end)
            if next == 0x20 || next == 0x09 {
                end = NSMaxRange(source.paragraphRange(for: NSRange(location: end, length: 0)))
            }
        }
        if start > 0 {
            var precedingStart = 0
            var precedingContentEnd = 0
            source.getLineStart(
                &precedingStart,
                end: nil,
                contentsEnd: &precedingContentEnd,
                for: NSRange(location: start - 1, length: 0)
            )
            if precedingContentEnd > precedingStart,
               canEndHardBreak(source.character(at: precedingContentEnd - 1)) {
                start = precedingStart
            }
        }
        return NSRange(location: start, length: end - start)
    }

    /// The lines whose style can follow from an edit of the lines in `edit`. The gap between two
    /// blocks belongs to one of them or to the first empty line between them. The indent of a list
    /// carries on across empty lines and indented lines below it, also in a quote, and a callout
    /// in a quote goes on to the end of its lines.
    public static func linesStyled(withEditOf edit: NSRange, in source: NSString) -> NSRange {
        let edit = edit.clamped(to: NSRange(location: 0, length: source.length))
        let start = max(0, edit.location - 1)
        let end = min(source.length, NSMaxRange(edit) + 1)
        var lines = source.paragraphRange(for: NSRange(location: start, length: end - start))
        while lines.location > 0, isBlank(
            source.paragraphRange(for: NSRange(location: lines.location, length: 0)),
            in: source
        ) {
            lines = NSUnionRange(lines, source.paragraphRange(for: NSRange(location: lines.location - 1, length: 0)))
        }
        while NSMaxRange(lines) < source.length {
            let next = source.paragraphRange(for: NSRange(location: NSMaxRange(lines), length: 0))
            lines = NSUnionRange(lines, next)
            if !continuesLinesAbove(next, in: source) { break }
        }
        return lines
    }

    /// Those lines, and all others of the blocks that begin in them. The code of a list item can be
    /// written without an indent, and still moves with the fence above it.
    public static func linesStyled(
        withEditOf edit: NSRange, in source: NSString, orderedBlocks blocks: [MarkdownBlock]
    ) -> NSRange {
        let lines = linesStyled(withEditOf: edit, in: source)
        let next = MarkdownAttributeRenderer.firstBlockIndex(startingAtOrAfter: NSMaxRange(lines), in: blocks)
        var end = NSMaxRange(lines)
        for block in blocks[..<next].reversed() {
            guard block.sourceRange.location >= lines.location else { break }
            end = max(end, NSMaxRange(block.sourceRange))
        }
        let range = NSRange(location: lines.location, length: min(end, source.length) - lines.location)
        return source.paragraphRange(for: range)
    }

    private static func isBlank(_ line: NSRange, in source: NSString) -> Bool {
        (line.location..<NSMaxRange(line)).allSatisfy { [0x20, 0x09, 0x0D, 0x0A].contains(source.character(at: $0)) }
    }

    /// Whether the place of `line` can depend on lines above its neighbor.
    private static func continuesLinesAbove(_ line: NSRange, in source: NSString) -> Bool {
        let markers = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
        let start = NSMaxRange(markers.range)
        return markers.depth > 1 || start == NSMaxRange(line)
            || [0x20, 0x09, 0x0D, 0x0A].contains(source.character(at: start))
    }

    /// A hard-break span ends in a space, backslash, or the closer of a br tag.
    static func canEndHardBreak(_ character: unichar) -> Bool {
        character == 0x20 || character == 0x5C || character == 0x3E
    }

    public static func intersects(_ a: NSRange, _ b: NSRange) -> Bool {
        guard a.location != NSNotFound, b.location != NSNotFound else { return false }
        let aEnd = a.location + a.length
        let bEnd = b.location + b.length
        return a.location <= bEnd && b.location <= aEnd
    }

    /// The first whole character of `range`. A drawn block hangs on this part of its hidden
    /// source. A style that begins inside an emoji makes the system choose wrong fonts for all
    /// text after it: Chinese words lose their bold style.
    static func firstCharacter(of range: NSRange, in source: NSString) -> NSRange {
        guard range.length > 0, NSMaxRange(range) <= source.length else { return range }
        let end = NSMaxRange(source.rangeOfComposedCharacterSequence(at: range.location))
        return NSRange(location: range.location, length: min(end, NSMaxRange(range)) - range.location)
    }

    /// The part of `range` after its first whole character.
    static func afterFirstCharacter(of range: NSRange, in source: NSString) -> NSRange {
        let start = NSMaxRange(firstCharacter(of: range, in: source))
        return NSRange(location: start, length: NSMaxRange(range) - start)
    }
}

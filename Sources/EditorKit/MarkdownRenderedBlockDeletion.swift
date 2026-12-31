import Foundation
import MarkdownCore
import MarkdownRender

/// Deleting toward something drawn as one object. The first press selects the
/// whole object and the next removes it, so a press never cuts into source the
/// person cannot see.
public enum MarkdownRenderedBlockDeletion {
    public enum Action: Equatable {
        case select(NSRange)
        case remove(MarkdownBlockEdit)
    }

    /// Resolves what the current presentation draws. The editors differ in how
    /// they find it, so the rules here ask instead of reading their storage.
    public struct Presentation {
        /// A closed code or math block whose fence sits at the location.
        public let fencedBlock: (_ marker: Int, _ edge: MarkdownCodeFenceEdge) -> NSRange?
        /// A table grid, contents list or horizontal rule covering the location.
        public let renderedBlock: (_ location: Int) -> NSRange?
        /// The source of an image drawn on its own line, covering the location.
        public let image: (_ location: Int) -> NSRange?

        public init(
            fencedBlock: @escaping (Int, MarkdownCodeFenceEdge) -> NSRange?,
            renderedBlock: @escaping (Int) -> NSRange?,
            image: @escaping (Int) -> NSRange? = { _ in nil }
        ) {
            self.fencedBlock = fencedBlock
            self.renderedBlock = renderedBlock
            self.image = image
        }
    }

    /// Images alone on a line stay drawn beside the caret. An image inside a
    /// sentence shows its source there and is edited as text.
    public static func drawnImageRange(at location: Int, in rendered: NSAttributedString) -> NSRange? {
        guard (0..<rendered.length).contains(location),
              rendered.attribute(.hiMarkdownFrozenBlockMarkup, at: location, effectiveRange: nil) != nil
        else { return nil }
        let source = rendered.string as NSString
        let line = source.lineRange(for: NSRange(location: location, length: 0))
        let start = source.rangeOfCharacter(from: nonWhitespace, range: line).location
        let end = source.rangeOfCharacter(from: nonWhitespace, options: .backwards, range: line)
        guard start != NSNotFound, end.location != NSNotFound else { return nil }
        let content = NSRange(location: start, length: NSMaxRange(end) - start)
        guard NSLocationInRange(location, content) else { return nil }
        // List markers are frozen too, but only as far as the marker.
        var frozen = NSRange()
        _ = rendered.attribute(
            .hiMarkdownFrozenBlockMarkup, at: location, longestEffectiveRange: &frozen, in: line
        )
        guard NSIntersectionRange(frozen, content) == content else { return nil }
        var hasPreview = false
        rendered.enumerateAttribute(.hiMarkdownImagePreview, in: content) { value, _, stop in
            if value != nil { hasPreview = true; stop.pointee = true }
        }
        return hasPreview ? content : nil
    }

    private static let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted

    public static func action(
        in source: NSString, selection: NSRange, forward: Bool, crossesBlankLines: Bool = false,
        presentation: Presentation
    ) -> Action? {
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return nil }
        guard selection.length == 0 else {
            return removal(of: selection, in: source, presentation: presentation).map(Action.remove)
        }

        // The caret can rest beside a drawn image, next to its hidden closing
        // parenthesis. A native delete there would only break the reference.
        let neighbor = forward ? selection.location : selection.location - 1
        if (0..<source.length).contains(neighbor), let image = presentation.image(neighbor) {
            return .select(image)
        }

        let line = source.lineRange(for: selection)
        let quote = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
        let atQuotedContentStart = !forward && quote.depth > 0 && selection.location == NSMaxRange(quote.range)
        let atItemCodeStart = !forward && isAtStartOfItemCode(selection.location, line: line, in: source)
        let boundaryCaret = atQuotedContentStart || atItemCodeStart ? line.location : selection.location
        let adjacent = forward ? boundaryCaret : boundaryCaret - 1
        guard (0..<source.length).contains(adjacent), isLineEnding(source.character(at: adjacent)) else { return nil }

        if atQuotedContentStart {
            // A literal greater-than sign can also start a line in an
            // unquoted math or code block. Only bridge the quote prefix if
            // the neighboring fence could belong to the same quote.
            let previous = source.lineRange(for: NSRange(location: adjacent, length: 0))
            guard MarkdownBlockquote.markerRun(atLineStart: previous.location, in: source).depth == quote.depth
            else { return nil }
        }

        if let marker = MarkdownFencedBlockDeletion.adjacentMarker(
            in: source, caret: boundaryCaret, forward: forward, crossesBlankLines: crossesBlankLines
        ) {
            let edges: [MarkdownCodeFenceEdge] = forward ? [.opening, .closing] : [.closing, .opening]
            for edge in edges where !atQuotedContentStart || edge == .opening {
                if let block = presentation.fencedBlock(marker, edge),
                   MarkdownFencedBlockDeletion.protectsBoundary(
                       of: block, caret: selection.location, forward: forward, edge: edge
                   ) {
                    return .select(block)
                }
            }
        }

        guard !atQuotedContentStart else { return nil }
        let search = forward
            ? NSRange(location: adjacent, length: source.length - adjacent)
            : NSRange(location: 0, length: adjacent + 1)
        let content = source.rangeOfCharacter(from: nonWhitespace, options: forward ? [] : .backwards, range: search)
        guard content.location != NSNotFound,
              let block = presentation.renderedBlock(content.location)
              ?? (joinsText(at: selection.location, forward: forward, in: source)
                  ? presentation.image(content.location)
                  : nil),
              forward ? selection.location < block.location : NSMaxRange(block) < selection.location
        else { return nil }
        return .select(block)
    }

    /// Whether the caret is in front of the first line of the code that a list item starts with. The
    /// indentation there belongs to the item.
    private static func isAtStartOfItemCode(_ caret: Int, line: NSRange, in source: NSString) -> Bool {
        guard line.location > 0, caret > line.location else { return false }
        let above = source.lineRange(for: NSRange(location: line.location - 1, length: 0))
        guard let fence = MarkdownCodeFence(startingItemOn: above, in: source) else { return false }
        let before = NSRange(location: line.location, length: caret - line.location)
        let indent = MarkdownListMarkerGeometry.leadingIndent(in: source, line: before)
        return indent.length == before.length && indent.column <= fence.itemColumn
    }

    /// Whether deleting the line break would pull written text onto the
    /// neighboring line. An empty line beside an image can simply go away.
    private static func joinsText(at caret: Int, forward: Bool, in source: NSString) -> Bool {
        let line = source.lineRange(for: NSRange(location: caret, length: 0))
        let retained = forward
            ? NSRange(location: line.location, length: caret - line.location)
            : NSRange(location: caret, length: NSMaxRange(line) - caret)
        return source.rangeOfCharacter(from: nonWhitespace, range: retained).location != NSNotFound
    }

    private static func removal(
        of selection: NSRange, in source: NSString, presentation: Presentation
    ) -> MarkdownBlockEdit? {
        let fenced = MarkdownFencedBlockDeletion.openingMarker(in: selection, source: source)
            .flatMap { presentation.fencedBlock($0, .opening) }
        guard fenced == selection || presentation.renderedBlock(selection.location) == selection
            || presentation.image(selection.location) == selection else { return nil }
        return removing(selection, in: source)
    }

    /// Removes a whole block. The text around it stays apart, without a gap where the block was.
    public static func removing(_ block: NSRange, in source: NSString) -> MarkdownBlockEdit {
        let range = rangeWithSeparator(for: block, in: source)
        return MarkdownBlockEdit(
            replacementRange: range,
            replacementString: "",
            selectedRangeAfterEdit: NSRange(location: range.location, length: 0)
        )
    }

    /// Reuse the blank separator on either side. When each side has a single
    /// terminator, leave both so the two paragraphs remain separate.
    private static func rangeWithSeparator(for selection: NSRange, in source: NSString) -> NSRange {
        // Indentation in front of the block goes with it. Left behind, it would
        // move the next block into the list above.
        let lineStart = source.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let indent = NSRange(location: lineStart, length: selection.location - lineStart)
        let isIndented = indent.length > 0
            && source.rangeOfCharacter(from: nonWhitespace, range: indent).location == NSNotFound
        // Without its code, a list item is empty and goes on.
        if indent.length > 0, !isIndented { return selection }
        let block = isIndented ? NSUnionRange(indent, selection) : selection
        let before = source.rangeOfCharacter(
            from: nonWhitespace, options: .backwards, range: NSRange(location: 0, length: block.location)
        )
        let after = source.rangeOfCharacter(
            from: nonWhitespace,
            range: NSRange(location: NSMaxRange(block), length: source.length - NSMaxRange(block))
        )
        let followingStart = after.location == NSNotFound ? source.length : source.lineRange(for: after).location
        guard before.location != NSNotFound else {
            return NSRange(location: block.location, length: followingStart - block.location)
        }
        let precedingLine = source.lineRange(for: before)
        let precedingEnd = NSMaxRange(MarkdownBlockEditor.lineContentRange(in: source, lineRange: precedingLine))
        let throughBlock = NSRange(location: precedingEnd, length: NSMaxRange(block) - precedingEnd)
        if after.location == NSNotFound { return throughBlock }
        if NSMaxRange(precedingLine) < block.location {
            return NSRange(location: block.location, length: followingStart - block.location)
        }
        return NSMaxRange(source.lineRange(for: block)) < followingStart ? throughBlock : block
    }

    private static func isLineEnding(_ unit: unichar) -> Bool { unit == 0x0A || unit == 0x0D }
}

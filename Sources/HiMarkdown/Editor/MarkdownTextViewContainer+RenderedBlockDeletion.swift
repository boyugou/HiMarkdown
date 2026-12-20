import AppKit

extension MarkdownTextViewContainer {
    private static let nonWhitespace = CharacterSet.whitespacesAndNewlines.inverted

    /// The first delete command selects the rendered block. Its selection
    /// covers the visible block only, so the adjoining paragraphs stay clear.
    func handleRenderedBlockDeletion(forward: Bool, crossesBlankLines: Bool = false) -> Bool {
        guard !sourceCodeMode, let selection = singleSelectedRange() else { return false }
        let source = sourceTextStorage.string as NSString

        if selection.length > 0 {
            let fenced = MarkdownFencedBlockDeletion.openingMarker(in: selection, source: source).flatMap {
                currentFencedBlock(at: $0, opening: true, source: source)
            }
            guard fenced == selection || currentRenderedBlock(at: selection.location, selection: selection) ==
                selection else { return false }
            let removal = removalRange(for: selection, in: source)
            textView.breakUndoCoalescing()
            apply(MarkdownBlockEdit(
                replacementRange: removal,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: removal.location, length: 0)
            ))
            textView.breakUndoCoalescing()
            return true
        }

        let line = source.lineRange(for: selection)
        let quote = MarkdownBlockquote.markerRun(atLineStart: line.location, in: source)
        let atQuotedContentStart = !forward && quote.depth > 0 && selection.location == NSMaxRange(quote.range)
        let boundaryCaret = atQuotedContentStart ? line.location : selection.location
        let adjacent = forward ? boundaryCaret : boundaryCaret - 1
        guard (0..<source.length).contains(adjacent) else { return false }
        let character = source.character(at: adjacent)
        guard character == 0x0A || character == 0x0D else { return false }

        if atQuotedContentStart {
            // A literal greater-than sign can also start a line in an
            // unquoted math or code block. Only bridge the quote prefix if
            // the neighboring fence could belong to the same quote.
            let previous = source.lineRange(for: NSRange(location: adjacent, length: 0))
            guard MarkdownBlockquote.markerRun(atLineStart: previous.location, in: source).depth == quote.depth
            else { return false }
        }

        if let marker = MarkdownFencedBlockDeletion.adjacentMarker(
            in: source, caret: boundaryCaret, forward: forward, crossesBlankLines: crossesBlankLines
        ) {
            for opening in [forward, !forward] where !atQuotedContentStart || opening {
                if let block = currentFencedBlock(at: marker, opening: opening, source: source),
                   MarkdownFencedBlockDeletion.protectsBoundary(
                       of: block, caret: selection.location, forward: forward, opening: opening
                   ) {
                    textView.setSelectedRange(block)
                    return true
                }
            }
        }

        guard !atQuotedContentStart else { return false }
        let searchRange = forward
            ? NSRange(location: adjacent, length: source.length - adjacent)
            : NSRange(location: 0, length: adjacent + 1)
        let nextContent = source.rangeOfCharacter(
            from: Self.nonWhitespace, options: forward ? [] : .backwards, range: searchRange
        )
        guard nextContent.location != NSNotFound,
              let block = currentRenderedBlock(at: nextContent.location, selection: selection),
              forward ? selection.location < block.location : NSMaxRange(block) < selection.location
        else { return false }
        textView.setSelectedRange(block)
        return true
    }

    private func currentFencedBlock(at marker: Int, opening: Bool, source: NSString) -> NSRange? {
        if lastRenderedTextVersion == textVersion, let blocks = lastRenderedReparseBlocks {
            return MarkdownFencedBlockDeletion.blockRange(
                at: marker, opening: opening, source: source, sourceOrderedBlocks: blocks, index: lastRenderedBlockIndex
            )
        }
        let document = currentParsedDocument(source: sourceTextStorage.string)
        return MarkdownFencedBlockDeletion.blockRange(
            at: marker, opening: opening, source: source,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        )
    }

    private func currentRenderedBlock(at location: Int, selection: NSRange) -> NSRange? {
        guard let candidate = textView.renderedBlockRange(at: location) else { return nil }
        guard lastRenderedTextVersion != textVersion else { return candidate }
        // TextKit can inherit a grid's attributes while replacing its source.
        // Resolve this boundary against the current presentation.
        applyMarkdownRendering(preservingSelection: true)
        guard lastRenderedTextVersion == textVersion, singleSelectedRange() == selection else { return nil }
        return textView.renderedBlockRange(at: location)
    }

    /// Reuse the blank separator on either side. When each side has a single
    /// terminator, leave both so the two paragraphs remain separate.
    private func removalRange(for block: NSRange, in source: NSString) -> NSRange {
        let before = source.rangeOfCharacter(
            from: Self.nonWhitespace, options: .backwards, range: NSRange(location: 0, length: block.location)
        )
        let after = source.rangeOfCharacter(
            from: Self.nonWhitespace, range: NSRange(
                location: NSMaxRange(block),
                length: source.length - NSMaxRange(block)
            )
        )
        let followingStart = after.location == NSNotFound ? source.length : source.lineRange(for: after).location
        guard before.location != NSNotFound else {
            return NSRange(location: block.location, length: followingStart - block.location)
        }
        let precedingLine = source.lineRange(for: before)
        if after.location == NSNotFound {
            let precedingContent = MarkdownBlockEditor.lineContentRange(in: source, lineRange: precedingLine)
            return NSRange(
                location: NSMaxRange(precedingContent),
                length: NSMaxRange(block) - NSMaxRange(precedingContent)
            )
        }
        if NSMaxRange(precedingLine) < block.location {
            return NSRange(location: block.location, length: followingStart - block.location)
        }
        if NSMaxRange(source.lineRange(for: block)) < followingStart {
            let precedingContent = MarkdownBlockEditor.lineContentRange(in: source, lineRange: precedingLine)
            return NSRange(
                location: NSMaxRange(precedingContent),
                length: NSMaxRange(block) - NSMaxRange(precedingContent)
            )
        }
        return block
    }
}

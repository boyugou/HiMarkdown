import AppKit
import MarkdownRender

extension MarkdownTextView {
    /// On a freshly rendered panel, TextKit can extend Down *upwards*
    /// until it has laid out the compressed rows around the caret. Asking
    /// for just the insertion point or its line is insufficient.
    func prepareForVerticalCodeMovement() {
        guard !hasMarkedText(), markdownContainer?.sourceCodeMode == false,
              let storage = textStorage, storage.length > 0, let layoutManager, let textContainer else { return }
        let selection = selectedRange()
        guard NSMaxRange(selection) <= storage.length else { return }
        func inCode(_ offset: Int) -> Bool {
            storage.attribute(.hiMarkdownCodeBlock, at: min(offset, storage.length - 1), effectiveRange: nil) != nil
        }
        guard inCode(selection.location) || (selection.length > 0 && inCode(NSMaxRange(selection) - 1)) else { return }
        let origin = textContainerOrigin
        let viewport = visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
        layoutManager.ensureLayout(forBoundingRect: viewport, in: textContainer)
    }

    /// A code panel has two kinds of visible selection. Inside it the text
    /// remains editable. Crossing into it from prose includes both hidden
    /// delimiters, so replacing the selection cannot leave a dangling fence.
    func selectionRespectingCodePanels(_ range: NSRange, reversing original: NSRange?) -> NSRange {
        guard let storage = textStorage, range.length > 0, NSMaxRange(range) <= storage.length else { return range }
        let start = range.location
        let end = NSMaxRange(range)
        let lastHit = codeFenceEdge(at: end) == .opening ? end : end - 1
        // A selection entirely within one editable run is already correct.
        // In particular, avoid re-pairing the fences of a long quoted block
        // as the pointer travels across its text.
        if let run = storage.attribute(
               .hiMarkdownCodeBlock,
               at: start,
               effectiveRange: nil
           ) as? MarkdownCodeBlockBackground,
           lastHit < storage.length, codeFenceEdge(at: start) == nil, codeFenceEdge(at: end) == nil,
           codeFenceEdge(at: lastHit) == nil, frozenBlockMarkupRange(at: start) == nil,
           storage
               .attribute(.hiMarkdownCodeBlock, at: lastHit, effectiveRange: nil) as? MarkdownCodeBlockBackground === run {
            return range
        }
        let first = codePanel(at: start, in: storage)
        if let first, first.contains(lastHit) {
            return first.adjusting(range, reversing: original)
        }
        var result = first?.adjusting(range, reversing: original) ?? range
        if let last = codePanel(at: lastHit, in: storage) {
            result = last.adjusting(result, reversing: original)
        }
        return result
    }

    private func codePanel(at index: Int, in storage: NSTextStorage) -> SelectableCodePanel? {
        guard index < storage.length, let container = markdownContainer else { return nil }
        let edge = codeFenceEdge(at: index)
        guard edge != nil || storage.attribute(.hiMarkdownCodeBlock, at: index, effectiveRange: nil) != nil
        else { return nil }
        let source = storage.string as NSString
        let marker: Int
        if let edge {
            // A concealed line includes its CR/LF and any quote or list
            // prefix. Only the actual delimiter is in the parser's range.
            let line = source.lineRange(for: NSRange(location: index, length: 0))
            if edge == .opening {
                guard let opening = MarkdownFencedBlockDeletion.openingMarker(in: line, source: source)
                else { return nil }
                marker = opening
            } else {
                marker = source.rangeOfCharacter(
                    from: .whitespacesAndNewlines.inverted,
                    options: .backwards,
                    range: line
                ).location
                guard marker != NSNotFound else { return nil }
            }
        } else if source.character(at: index) == 10 || source.character(at: index) == 13 {
            // Quote rows exclude their trailing newline. A selection that
            // starts at the last code character's right edge still belongs
            // to the panel on that row.
            marker = source.lineRange(for: NSRange(location: index, length: 0)).location
        } else {
            marker = index
        }
        guard let block = container.currentFencedBlock(at: marker, source: source), block.length > 0,
              codeFenceEdge(at: block.location) == .opening,
              codeFenceEdge(at: NSMaxRange(block) - 1) == .closing else { return nil }
        let opening = source.lineRange(for: NSRange(location: block.location, length: 0))
        let closing = source.lineRange(for: NSRange(location: NSMaxRange(block) - 1, length: 0))
        let body: NSRange?
        if let first = codeFenceContentRedirect(forCharacterIndex: opening.location),
           let last = codeFenceContentRedirect(forCharacterIndex: closing.location), first <= last {
            body = NSRange(location: first, length: last - first)
        } else {
            body = nil
        }
        var before = opening.location
        if before > 0 {
            before -= 1
            if before > 0, source.character(at: before) == 10, source.character(at: before - 1) == 13 { before -= 1 }
        }
        return SelectableCodePanel(block: block, body: body, before: before, after: NSMaxRange(closing))
    }
}

private struct SelectableCodePanel {
    let block: NSRange
    let body: NSRange?
    let before: Int
    let after: Int

    func contains(_ index: Int) -> Bool { index >= block.location && index < after }

    func adjusting(_ proposed: NSRange, reversing original: NSRange?) -> NSRange {
        var start = proposed.location
        var end = NSMaxRange(proposed)
        if let body {
            let first = body.location, last = NSMaxRange(body)
            if start >= first, end <= last { return proposed }
            // An arrow inside code can land in the hidden row above or
            // below the body, even if the body has no characters yet.
            let inside = original.map { $0.location >= first && NSMaxRange($0) <= last }
                ?? (start >= first && start <= last || end >= first && end <= last)
            if inside, start >= block.location, end <= after {
                start = min(last, max(first, start))
                end = min(last, max(first, end))
                return NSRange(location: start, length: end - start)
            }
        }
        if start > block.location, start < after {
            let reversing = original.map { $0.location <= block.location && NSMaxRange($0) == end } == true
            let stopsAtProse = (original?.location ?? end) > after && start > (body.map(NSMaxRange) ?? block.location)
            start = reversing || stopsAtProse ? min(after, end) : block.location
        }
        if end >= block.location, end < NSMaxRange(block), start < end {
            let reversing = original.map { NSMaxRange($0) >= NSMaxRange(block) && $0.location == start } == true
            let stopsAtProse = (original.map(NSMaxRange) ?? start) < before && end <
                (body?.location ?? NSMaxRange(block))
            end = reversing || stopsAtProse ? max(before, start) : NSMaxRange(block)
        }
        return NSRange(location: start, length: end - start)
    }
}

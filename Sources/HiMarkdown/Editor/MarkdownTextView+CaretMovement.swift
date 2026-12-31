import AppKit
import MarkdownRender

/// Hidden source takes part in every caret movement of the system: list markers, the empty
/// line between two paragraphs, the delimiters around bold text, the rows behind a drawn
/// table. One key press has to pass all of it and rest where a caret is visible and typing
/// changes the text beside it.
extension MarkdownTextView {
    override func moveRight(_ sender: Any?) { moveCaret(forward: true) { super.moveRight(sender) } }
    override func moveForward(_ sender: Any?) { moveCaret(forward: true) { super.moveForward(sender) } }
    override func moveWordRight(_ sender: Any?) {
        moveCaret(forward: true, byWord: true) { super.moveWordRight(sender) }
    }

    override func moveWordForward(_ sender: Any?) {
        moveCaret(forward: true, byWord: true) { super.moveWordForward(sender) }
    }

    override func moveLeft(_ sender: Any?) { moveCaret(forward: false) { super.moveLeft(sender) } }
    override func moveBackward(_ sender: Any?) { moveCaret(forward: false) { super.moveBackward(sender) } }
    override func moveWordLeft(_ sender: Any?) {
        moveCaret(forward: false, byWord: true) { super.moveWordLeft(sender) }
    }

    override func moveWordBackward(_ sender: Any?) {
        moveCaret(forward: false, byWord: true) { super.moveWordBackward(sender) }
    }

    override func moveUp(_ sender: Any?) { moveCaretVertically(forward: false) { super.moveUp(sender) } }
    override func moveDown(_ sender: Any?) { moveCaretVertically(forward: true) { super.moveDown(sender) } }

    override func moveToBeginningOfDocument(_ sender: Any?) {
        prepareForBlockNavigation()
        guard hasGeneratedBlockLine(at: 0), !hasMarkedText() else {
            super.moveToBeginningOfDocument(sender)
            return
        }
        adjustingCaret { super.moveToBeginningOfDocument(sender) }
    }

    override func moveToEndOfDocument(_ sender: Any?) {
        prepareForBlockNavigation()
        guard let length = textStorage?.length, hasBlockWritingEdge(at: length), !hasMarkedText() else {
            super.moveToEndOfDocument(sender)
            return
        }
        adjustingCaret { super.moveToEndOfDocument(sender) }
    }

    /// At a folded edge, two source positions share a writing position.
    /// A key can reveal the interior one, but reversing that gesture must
    /// recover the original one even after the markers have become visible.
    struct InlineEntry {
        let outside: Int
        let inside: Int
        let selecting: Bool

        func anchors(_ range: NSRange) -> Bool {
            selecting == (range.length > 0) && (outside < inside ? range.location : NSMaxRange(range)) == inside
        }

        func returnsThroughMarker(to caret: Int) -> Bool {
            outside < inside ? outside <= caret && caret < inside : inside < caret && caret <= outside
        }
    }

    /// Runs a horizontal move, then continues in the same direction past hidden source.
    private func moveCaret(forward: Bool, byWord: Bool = false, by move: () -> Void) {
        adjustingCaret {
            let start = selectedRange()
            let entry = inlineEntry
            inlineEntry = nil
            move()
            guard selectedRange().length == 0, !hasMarkedText() else { return }
            if !byWord, start.length == 0, let entry, entry.anchors(start),
               entry.returnsThroughMarker(to: selectedRange().location) {
                settleCaret(at: entry.outside)
                return
            }
            // The left arrow moves forward through text that runs from right to left.
            var forward = forward
            if start.length == 0, selectedRange().location != start.location {
                forward = selectedRange().location > start.location
            }
            if inlineBody(beside: selectedRange().location, forward: forward) != nil { return }
            let body = !byWord && start.length == 0 ? inlineBody(beside: start.location, forward: forward) : nil
            if forward {
                finishForwardMove()
            } else {
                finishBackwardMove(from: start)
            }
            skipCodeFenceLine(forward: forward)
            let end = selectedRange().location
            if let body, start.location != end, (body.location...NSMaxRange(body)).contains(end) {
                inlineEntry = InlineEntry(outside: start.location, inside: end, selecting: false)
            }
        }
    }

    /// A step over the space next to a formatted word stays in prose.
    /// The next step enters the word. Use the same edge for destructive edits.
    func inlineBody(beside caret: Int, forward: Bool) -> NSRange? {
        guard isConcealedMarkup(at: forward ? caret : caret - 1),
              let editor = markdownContainer, !editor.sourceCodeMode,
              // The view still hides the delimiter after an adjacent space is
              // erased. The selection context resolves against the live text.
              let (_, spans) = editor.inlineSelectionContext(for: NSRange(location: caret, length: 0))
        else { return nil }
        return spans.first { span in
            let edge = forward ? span.sourceRange.location : NSMaxRange(span.sourceRange)
            return caret == edge && MarkupVisibilityPolicy.hasEditableBody(span)
        }?.contentRange
    }

    /// AppKit's one-character selection or deletion includes a literal
    /// delimiter. Start at the first visible grapheme, even inside a nested
    /// span. The inner boundary is also the caret after a replacement.
    func displayedInlineStep(in proposed: NSRange, from original: NSRange) -> NSRange? {
        let forward: Bool
        if proposed.location == original.location, NSMaxRange(proposed) > NSMaxRange(original) {
            forward = true
        } else if NSMaxRange(proposed) == NSMaxRange(original), proposed.location < original.location {
            forward = false
        } else { return nil }
        let edge = forward ? NSMaxRange(original) : original.location
        let target = forward ? NSMaxRange(proposed) : proposed.location
        guard let body = inlineBody(beside: edge, forward: forward),
              forward ? target <= body.location : target >= NSMaxRange(body) else { return nil }

        var index = forward ? body.location : NSMaxRange(body) - 1
        while NSLocationInRange(index, body), let hidden = concealedMarkupRun(at: index) {
            index = forward ? NSMaxRange(hidden) : hidden.location - 1
        }
        guard NSLocationInRange(index, body) else { return nil }
        let character = (string as NSString).rangeOfComposedCharacterSequence(at: index)
        guard NSIntersectionRange(character, body) == character else { return nil }
        return original.length == 0 ? character : NSUnionRange(original, character)
    }

    private func finishForwardMove() {
        snapCaretPastParagraphSeparator()
        if jumpOverGeneratedBlockIfInside(forward: true) { return }
        if jumpOverFrozenTableIfInside(forward: true) { return }
        skipConcealedMarkup(forward: true)
        snapCaretPastFrozenBlockMarkup()
    }

    private func finishBackwardMove(from start: NSRange) {
        if jumpOverGeneratedBlockIfInside(forward: false) { return }
        if jumpOverFrozenTableIfInside(forward: false) { return }
        let landing = selectedRange().location
        if start.length > 0 || crossesVisibleText(from: landing, to: start.location) {
            // The move passed something visible. Delimiters beside it take no width, so pass
            // them too, but stay on this line: its first letter is a place to stop.
            var caret = landing
            if var run = concealedMarkupRun(at: caret - 1) {
                let lineStart = (string as NSString).lineRange(for: selectedRange()).location
                while caret > lineStart, frozenBlockMarkupRange(at: caret - 1) == nil {
                    caret = max(lineStart, run.location)
                    guard let previous = concealedMarkupRun(at: caret - 1) else { break }
                    run = previous
                }
            }
            settleCaret(at: caret, forward: false)
            return
        }
        // Each round passes one hidden stretch: a marker, then the empty line above it.
        for _ in 0..<8 {
            skipConcealedMarkup(forward: false)
            let caret = selectedRange().location
            guard let hidden = frozenBlockMarkupRange(at: caret) ?? paragraphSeparatorRange(at: caret) else { return }
            guard hidden.location > 0 else {
                // Nothing is visible before the first marker of a document.
                settleCaret(at: start.location)
                return
            }
            settleCaret(at: lineEnd(before: hidden.location), forward: false)
            if jumpOverGeneratedBlockIfInside(forward: false) { return }
            if jumpOverFrozenTableIfInside(forward: false) { return }
        }
    }

    private func crossesVisibleText(from start: Int, to end: Int) -> Bool {
        var index = start
        while index < end {
            guard let run = concealedMarkupRun(at: index) ?? frozenBlockMarkupRange(at: index),
                  NSMaxRange(run) > index else { return true }
            index = NSMaxRange(run)
        }
        return false
    }

    /// The end of the line above, for a hidden stretch at the start of a line. A nested
    /// item's marker follows its indentation, where a caret is visible.
    private func lineEnd(before location: Int) -> Int {
        let source = string as NSString
        let line = source.lineRange(for: NSRange(location: location - 1, length: 0))
        return NSMaxRange(line) == location
            ? min(NSMaxRange(MarkdownBlockEditor.lineContentRange(in: source, lineRange: line)), location - 1)
            : location - 1
    }

    /// Runs a vertical move. It rests at the start of the text on the line it reaches, and
    /// never crosses back over a marker to another line.
    private func moveCaretVertically(forward: Bool, by move: () -> Void) {
        prepareForVerticalCodeMovement()
        adjustingCaret {
            let original = selectedRange()
            move()
            guard selectedRange().length == 0, !hasMarkedText() else { return }
            // AppKit can stop on the last visible row of an indented panel.
            // Leave wrapped rows to native movement until it actually stalls.
            if forward, selectedRange() == original, let end = textStorage?.length,
               original.location < end, codeFenceEdge(at: end) == .closing {
                let source = string as NSString
                let closer = source.lineRange(for: NSRange(location: end - 1, length: 0))
                if NSMaxRange(source.lineRange(for: original)) == closer.location {
                    settleCaret(at: end)
                    return
                }
            }
            // AppKit includes compressed separators and code delimiters in its
            // line count. Repeat the native move to keep the preferred column.
            for _ in 0..<8 {
                let caret = selectedRange().location
                guard paragraphSeparatorRange(at: caret) != nil || codeFenceEdge(at: caret) != nil else { break }
                move()
                if selectedRange().location == caret { break }
            }
            snapCaretPastParagraphSeparator()
            if jumpOverGeneratedBlockIfInside(forward: forward) { return }
            if jumpOverFrozenTableIfInside(forward: forward) { return }
            skipConcealedMarkup(forward: true)
            snapCaretPastFrozenBlockMarkup()
            skipCodeFenceLine(forward: forward)
        }
    }

    /// The rules for a resting caret stand down while a move passes hidden source.
    /// Otherwise they return the caret to where it came from, and the key does nothing.
    private func adjustingCaret(_ move: () -> Void) {
        let wasAdjusting = isAdjustingCaretAcrossConcealedRuns
        isAdjustingCaretAcrossConcealedRuns = true
        defer { isAdjustingCaretAcrossConcealedRuns = wasAdjusting }
        move()
        let caret = selectedRange()
        if !wasAdjusting, caret.length == 0, hasBlockWritingEdge(at: caret.location), !hasMarkedText() {
            markdownContainer?.navigatedBlockEdge = caret.location
            scrollRangeToVisible(caret)
        }
    }

    private func snapCaretPastParagraphSeparator() {
        guard let content = paragraphSeparatorCaretLocation(forCharacterIndex: selectedRange().location) else { return }
        settleCaret(at: content)
    }

    /// A bullet or checkbox marker keeps the body font to reserve the width of its glyph, so
    /// `skipConcealedMarkup` does not see it.
    private func snapCaretPastFrozenBlockMarkup() {
        guard let content = frozenBlockMarkupCaretRedirect(forCharacterIndex: selectedRange().location) else { return }
        settleCaret(at: content)
    }
}

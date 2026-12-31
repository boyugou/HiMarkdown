import AppKit

extension MarkdownTextViewContainer {
    /// Selection delegates run inside NSTextView's input transaction.
    /// Scroll once after the native selection and viewport have settled.
    func scheduleTypewriterRecenter() {
        guard typewriterMode, !textView.hasMarkedText() else { return }
        preservesTypewriterReadingPosition = false
        guard pendingTypewriterRecenter == nil else { return }
        let update = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingTypewriterRecenter = nil
            if isActiveEditor { recenterCursorIfNeeded() }
        }
        pendingTypewriterRecenter = update
        DispatchQueue.main.async(execute: update)
    }

    func cancelTypewriterRecenter() {
        pendingTypewriterRecenter?.cancel()
        pendingTypewriterRecenter = nil
    }

    /// Center the visible insertion line while leaving horizontal panning
    /// and the source selection under AppKit's control.
    func recenterCursorIfNeeded() {
        let clip = scrollView.contentView
        let viewport = clip.bounds
        guard !preservesTypewriterReadingPosition, !viewport.isEmpty,
              let line = typewriterInsertionLine() else { return }
        let requested = viewport.offsetBy(dx: 0, dy: line.midY - viewport.midY)
        let target = clip.constrainBoundsRect(requested).origin
        guard abs(target.y - viewport.minY) > 0.5 else { return }
        clip.scroll(to: target)
        scrollView.reflectScrolledClipView(clip)
    }

    func revealInsertionLineAfterTableOfContents() {
        guard isActiveEditor else { return }
        if typewriterMode {
            recenterCursorIfNeeded()
            return
        }
        guard let caret = singleSelectedRange(), caret.length == 0,
              let line = editorLineRect(at: caret.location, affinity: textView.selectionAffinity) else { return }
        let clip = scrollView.contentView
        let viewport = clip.bounds
        guard !viewport.isEmpty else { return }
        // Leave enough preceding context to show the final directory row
        // next to the editable line, including when correcting an overscroll.
        let padding = min(line.height * 2, max(0, (viewport.height - line.height) / 2))
        let top = line.minY - padding
        // TextKit's empty final fragment temporarily adds paragraph spacing
        // beyond the line. Avoid scrolling into that area before typing.
        let bottom = line.maxY + (caret.location == sourceTextStorage.length ? 0 : padding)
        let targetY = min(max(viewport.minY, bottom - viewport.height), top)
        guard abs(targetY - viewport.minY) > 0.5 else { return }
        let target = NSRect(x: viewport.minX, y: targetY, width: viewport.width, height: viewport.height)
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    /// A styled render can move the insertion line after a keyboard event.
    /// Preserve an existing writing position. A reader who has scrolled away
    /// from it keeps their viewport.
    func typewriterInsertionIsCentered() -> Bool {
        let viewport = scrollView.contentView.bounds
        guard typewriterMode, isActiveEditor, !viewport.isEmpty,
              let line = typewriterInsertionLine() else { return false }
        return abs(line.midY - viewport.midY) <= 1
    }

    private func typewriterInsertionLine() -> NSRect? {
        guard typewriterMode, textView.activeTableCellField == nil, !textView.hasMarkedText(),
              let insertion = singleSelectedRange(), insertion.length == 0 else { return nil }
        return editorLineRect(at: insertion.location, affinity: textView.selectionAffinity)
    }

    struct ModeViewportAnchor {
        let sourceLine: Int
        let offsetInLine: Int
        let affinity: NSSelectionAffinity
        let yInViewport: CGFloat
        let horizontalOrigin: CGFloat
    }

    func currentWritingViewportAnchor() -> ModeViewportAnchor? {
        guard let writingViewportAnchor, writingViewportAnchor.version == textVersion,
              textView.activeTableCellField == nil,
              singleSelectedRange() == writingViewportAnchor.selection else { return nil }
        return writingViewportAnchor.anchor
    }

    private struct ModeTableGrid {
        let firstSourceLine: Int
        let layout: MarkdownTableGridLayout
        let isHeaderless: Bool
        let rect: NSRect

        var scale: CGFloat { rect.width / layout.totalWidth }

        func rowRect(_ row: Int) -> NSRect? {
            guard let cell = layout.cellRect(row: row, column: 0) else { return nil }
            return NSRect(
                x: rect.minX,
                y: rect.minY + cell.minY * scale,
                width: rect.width,
                height: cell.height * scale
            )
        }
    }

    /// Capture the old geometry before committing a cell draft. A commit
    /// may already paint the new mode, but it keeps the same physical rows.
    func applyRenderingPreservingViewportAnchor() {
        let session = installedDocumentSessionID
        let readingAnchor = captureModeViewportAnchor()
        let gridTarget = captureTableGridEditingTarget(at: readingAnchor)
        tableSourceInput.modeSwitchTarget = gridTarget
        defer { tableSourceInput.modeSwitchTarget = nil }
        let cellTarget = sourceCodeMode ? captureTableSourceEditingTarget() : nil
        // A visually empty column can be absent from a ragged source row.
        // Give it a real source slot so typing cannot fill a different column.
        textView.dismissTableCellEditor(commit: true, materializesEmptyCell: cellTarget != nil)
        guard installedDocumentSessionID == session else { return }
        if isDeferringWidthTracking {
            // Resolve the new mode against the final column width so the
            // queued resize cannot reflow the document after restoring it.
            finalizeDeferredWidthTracking()
        } else {
            applyMarkdownRendering(preservingSelection: true)
        }
        guard installedDocumentSessionID == session else { return }
        // Even an unchanged cell leaves concealed grid attributes in place
        // until the source projection is installed. Map its selection after that.
        let cellAnchor = cellTarget.flatMap(restoreTableSourceEditingTarget)
        guard let anchor = cellAnchor ?? readingAnchor else { return }
        restoreModeViewportAnchor(anchor, ensuringLayout: cellAnchor != nil)
        if let gridTarget { restoreTableGridEditingTarget(gridTarget) }
    }

    func captureModeViewportAnchor(prefersInsertion: Bool = true) -> ModeViewportAnchor? {
        let viewport = scrollView.contentView.bounds
        guard let visible = textView.visibleCharacterRange(for: viewport) else { return nil }
        let starts = sourceTextStorage.sourceLineStarts
        let location: Int
        let affinity: NSSelectionAffinity
        let rect: NSRect

        // Use a visible insertion caret. A selection or an offscreen caret
        // leaves the viewport anchored to what the reader is looking at.
        if prefersInsertion, textView.activeTableCellField == nil, let selection = singleSelectedRange(),
           selection.length == 0,
           let caret = visibleModeCaretRect(at: selection.location, source: visible, viewport: viewport) {
            location = selection.location
            affinity = textView.selectionAffinity
            rect = caret
        } else if let grid = modeTableGrid(at: visible.location, lineStarts: starts),
                  (grid.rect.minY..<grid.rect.maxY).contains(viewport.minY),
                  let cell = grid.layout.cell(at: NSPoint(x: 0, y: (viewport.minY - grid.rect.minY) / grid.scale)),
                  let rowRect = grid.rowRect(cell.row) {
            // The separator is a physical source line and has no grid row.
            let sourceLine = grid.firstSourceLine + cell.row + (grid.isHeaderless || cell.row > 0 ? 1 : 0)
            guard starts.indices.contains(sourceLine) else { return nil }
            location = starts[sourceLine]
            affinity = .downstream
            rect = rowRect
        } else {
            location = visible.location
            affinity = .downstream
            guard let line = editorLineRect(at: location, affinity: affinity) else { return nil }
            rect = line
        }

        let line = MarkdownTextStorage.sourceLineIndex(at: location, in: starts)
        return ModeViewportAnchor(
            sourceLine: line,
            offsetInLine: location - starts[line],
            affinity: affinity,
            yInViewport: rect.minY - viewport.minY,
            horizontalOrigin: viewport.minX
        )
    }

    func restoreModeViewportAnchor(
        _ anchor: ModeViewportAnchor, ensuringLayout: Bool = false, previousOriginY: CGFloat? = nil
    ) {
        let starts = sourceTextStorage.sourceLineStarts
        guard starts.indices.contains(anchor.sourceLine) else { return }
        let start = starts[anchor.sourceLine]
        let source = sourceTextStorage.string as NSString
        var end = start
        source.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: start, length: 0))
        let location = min(start + anchor.offsetInLine, end)
        if ensuringLayout { ensureLayoutThroughSourceLocation(location) }
        let clip = scrollView.contentView
        func viewportForAnchor() -> NSRect? {
            let line: NSRect?
            if let grid = modeTableGrid(at: location, lineStarts: starts) {
                let physicalRow = anchor.sourceLine - grid.firstSourceLine
                line = grid.rowRect(max(0, physicalRow - 1))
            } else {
                line = editorLineRect(at: location, affinity: anchor.affinity)
            }
            guard let line else { return nil }
            // A large rendered block can collapse to one source line. Show its
            // marker when the previous offset would push it offscreen.
            let y = line.minY - (anchor.yInViewport > -line.height ? anchor.yInViewport : 0)
            return NSRect(origin: NSPoint(x: anchor.horizontalOrigin, y: y), size: clip.bounds.size)
        }
        guard let firstTarget = viewportForAnchor() else { return }
        var target = firstTarget
        if !ensuringLayout, let previousOriginY, abs(firstTarget.minY - previousOriginY) > 1 {
            // On tab reuse TextKit may still estimate the height of unlaid
            // paragraphs above this fragment. Materialize the prefix only if
            // the estimated position differs from its last measured position.
            ensureLayoutThroughSourceLocation(location)
            if let resolved = viewportForAnchor() { target = resolved }
        }
        if clip.constrainBoundsRect(target).minY < target.minY - 1,
           let manager = textView.layoutManager, let textContainer = textView.textContainer {
            // TextKit can report a provisional document height after a full
            // restyle. Lay out the destination viewport before clamping to it.
            manager.ensureLayout(forBoundingRect: visibleTextContainerRect(for: target), in: textContainer)
            if let resolved = viewportForAnchor() { target = resolved }
        }
        clip.scroll(to: clip.constrainBoundsRect(target).origin)
        scrollView.reflectScrolledClipView(clip)
    }

    private func visibleModeCaretRect(at location: Int, source: NSRange, viewport: NSRect) -> NSRect? {
        // TextKit represents a wrapped-line boundary with a single UTF-16 offset.
        let probe = lineProbeLocation(at: location, affinity: textView.selectionAffinity)
        guard NSLocationInRange(probe, source) ||
            location == sourceTextStorage.length && location == NSMaxRange(source),
            let line = editorLineRect(at: location, affinity: textView.selectionAffinity),
            (viewport.minY..<viewport.maxY).contains(line.midY) else { return nil }
        return line
    }

    private func lineProbeLocation(at location: Int, affinity: NSSelectionAffinity) -> Int {
        guard affinity == .upstream, location > 0,
              !sourceTextStorage.isSourceLineBreak(at: location - 1) else { return location }
        return location - 1
    }

    /// The TextKit line fragment for an insertion offset, including a trailing
    /// empty line and both sides of a visual wrap boundary.
    private func editorLineRect(at location: Int, affinity: NSSelectionAffinity) -> NSRect? {
        let length = sourceTextStorage.length
        guard (0...length).contains(location),
              let manager = textView.layoutManager, let textContainer = textView.textContainer else { return nil }
        let origin = textView.textContainerOrigin
        if length == 0 {
            let font = textView.typingAttributes[.font] as? NSFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
            let style = textView.typingAttributes[.paragraphStyle] as? NSParagraphStyle
            let multiple = style.map { $0.lineHeightMultiple > 0 ? $0.lineHeightMultiple : 1 } ?? 1
            return NSRect(origin: origin, size: NSSize(
                width: textContainer.size.width, height: manager.defaultLineHeight(for: font) * multiple
            ))
        }
        let probeLocation = lineProbeLocation(at: location, affinity: affinity)
        let probe = NSRange(location: min(probeLocation, length - 1), length: 1)
        manager.ensureLayout(forCharacterRange: probe)
        let line: NSRect
        if location == length, manager.extraLineFragmentTextContainer === textContainer {
            line = manager.extraLineFragmentRect
        } else {
            guard let glyph = textView.renderableGlyphRange(forCharacterRange: probe) else { return nil }
            line = manager.lineFragmentRect(forGlyphAt: glyph.location, effectiveRange: nil)
        }
        return line.offsetBy(dx: origin.x, dy: origin.y)
    }

    private func modeTableGrid(at location: Int, lineStarts: [Int]) -> ModeTableGrid? {
        guard let range = textView.frozenTableBlock(containing: location), NSLocationInRange(location, range),
              let rendered = textView.renderedGrid(in: range),
              let layout = rendered.glyph.tableLayout else { return nil }
        let firstLine = MarkdownTextStorage.sourceLineIndex(at: range.location, in: lineStarts)
        return ModeTableGrid(
            firstSourceLine: firstLine,
            layout: layout,
            isHeaderless: rendered.glyph.isHeaderlessTable,
            rect: rendered.rect
        )
    }
}

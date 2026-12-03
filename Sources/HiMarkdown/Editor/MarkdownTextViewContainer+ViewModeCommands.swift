import AppKit

extension MarkdownTextViewContainer {
    /// Scrolls the enclosing scroll view so the line containing the current
    /// insertion point sits approximately at the vertical center of the
    /// visible viewport. No-op when typewriter mode is disabled or when
    /// required layout state (selection, layout manager, text container,
    /// enclosing scroll view) is unavailable.
    func recenterCursorIfNeeded() {
        guard typewriterMode,
              let selectedRange = singleSelectedRange(),
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(location: selectedRange.location, length: 0),
            actualCharacterRange: nil
        )
        let lineRect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        let inset = textView.textContainerInset
        let lineY = lineRect.midY + inset.height
        guard let scrollView = textView.enclosingScrollView else { return }
        let visibleHeight = scrollView.contentView.bounds.height
        let targetOriginY = max(0, lineY - visibleHeight / 2)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetOriginY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private struct ModeViewportAnchor {
        let sourceLine: Int
        let offsetInLine: Int
        let affinity: NSSelectionAffinity
        let yInViewport: CGFloat
        let horizontalOrigin: CGFloat
    }

    private struct ModeTableGrid {
        let firstSourceLine: Int
        let layout: MarkdownTableGridLayout
        let isHeaderless: Bool
        let rect: NSRect

        var scale: CGFloat { rect.width / layout.totalWidth }

        func rowRect(_ row: Int) -> NSRect? {
            guard let cell = layout.cellRect(row: row, column: 0) else { return nil }
            return NSRect(x: rect.minX, y: rect.minY + cell.minY * scale,
                          width: rect.width, height: cell.height * scale)
        }
    }

    /// Capture the old geometry before committing a cell draft. A commit
    /// may already paint the new mode, but it keeps the same physical rows.
    func applyRenderingPreservingViewportAnchor() {
        let session = installedDocumentSessionID
        let anchor = captureModeViewportAnchor()
        textView.dismissTableCellEditor(commit: true)
        if isDeferringWidthTracking {
            // Resolve the new mode against the final column width so the
            // queued resize cannot reflow the document after restoring it.
            pendingTextContainerWidthRestore?.cancel()
            pendingTextContainerWidthRestore = nil
            finalizeDeferredWidthTracking()
        } else {
            applyMarkdownRendering(preservingSelection: true)
        }
        guard let anchor, installedDocumentSessionID == session else { return }
        restoreModeViewportAnchor(anchor)
    }

    private func captureModeViewportAnchor() -> ModeViewportAnchor? {
        let viewport = scrollView.contentView.bounds
        guard let visible = textView.visibleCharacterRange(for: viewport) else { return nil }
        let starts = sourceTextStorage.sourceLineStarts
        let location: Int
        let affinity: NSSelectionAffinity
        let rect: NSRect

        // Use a visible insertion caret. A selection or an offscreen caret
        // leaves the viewport anchored to what the reader is looking at.
        if textView.activeTableCellField == nil, let selection = singleSelectedRange(), selection.length == 0,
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
            guard let line = modeLineRect(at: location, affinity: affinity) else { return nil }
            rect = line
        }

        let line = MarkdownTextStorage.sourceLineIndex(at: location, in: starts)
        return ModeViewportAnchor(sourceLine: line, offsetInLine: location - starts[line], affinity: affinity,
                                  yInViewport: rect.minY - viewport.minY, horizontalOrigin: viewport.minX)
    }

    private func restoreModeViewportAnchor(_ anchor: ModeViewportAnchor) {
        let starts = sourceTextStorage.sourceLineStarts
        guard starts.indices.contains(anchor.sourceLine) else { return }
        let start = starts[anchor.sourceLine]
        let source = sourceTextStorage.string as NSString
        var end = start
        source.getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: start, length: 0))
        let location = min(start + anchor.offsetInLine, end)
        let clip = scrollView.contentView
        func viewportForAnchor() -> NSRect? {
            let line: NSRect?
            if let grid = modeTableGrid(at: location, lineStarts: starts) {
                let physicalRow = anchor.sourceLine - grid.firstSourceLine
                line = grid.rowRect(max(0, physicalRow - 1))
            } else {
                line = modeLineRect(at: location, affinity: anchor.affinity)
            }
            guard let line else { return nil }
            // A large rendered block can collapse to one source line. Show its
            // marker when the previous offset would push it offscreen.
            let y = line.minY - (anchor.yInViewport > -line.height ? anchor.yInViewport : 0)
            return NSRect(origin: NSPoint(x: anchor.horizontalOrigin, y: y), size: clip.bounds.size)
        }
        guard let firstTarget = viewportForAnchor() else { return }
        var target = firstTarget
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
        let probe = modeCaretProbeLocation(at: location, affinity: textView.selectionAffinity)
        guard NSLocationInRange(probe, source) ||
                location == sourceTextStorage.length && location == NSMaxRange(source),
              let line = modeLineRect(at: location, affinity: textView.selectionAffinity),
              (viewport.minY..<viewport.maxY).contains(line.midY) else { return nil }
        return line
    }

    private func modeCaretProbeLocation(at location: Int, affinity: NSSelectionAffinity) -> Int {
        guard affinity == .upstream, location > 0 else { return location }
        let starts = sourceTextStorage.sourceLineStarts
        let line = MarkdownTextStorage.sourceLineIndex(at: location, in: starts)
        return location > starts[line] ? location - 1 : location
    }

    private func modeLineRect(at location: Int, affinity: NSSelectionAffinity) -> NSRect? {
        let length = sourceTextStorage.length
        guard length > 0, (0...length).contains(location),
              let manager = textView.layoutManager, let textContainer = textView.textContainer else { return nil }
        let probeLocation = modeCaretProbeLocation(at: location, affinity: affinity)
        let probe = NSRange(location: min(probeLocation, length - 1), length: 1)
        manager.ensureLayout(forCharacterRange: probe)
        let line: NSRect
        if location == length, manager.extraLineFragmentTextContainer === textContainer {
            line = manager.extraLineFragmentRect
        } else {
            guard let glyph = textView.renderableGlyphRange(forCharacterRange: probe) else { return nil }
            line = manager.lineFragmentRect(forGlyphAt: glyph.location, effectiveRange: nil)
        }
        return line.offsetBy(dx: textView.textContainerOrigin.x, dy: textView.textContainerOrigin.y)
    }

    private func modeTableGrid(at location: Int, lineStarts: [Int]) -> ModeTableGrid? {
        guard let range = textView.frozenTableBlock(containing: location), NSLocationInRange(location, range) else { return nil }
        let firstLine = MarkdownTextStorage.sourceLineIndex(at: range.location, in: lineStarts)
        let end = lineStarts.indices.contains(firstLine + 1) ? lineStarts[firstLine + 1] : NSMaxRange(range)
        let header = NSRange(location: range.location, length: end - range.location)
        var result: ModeTableGrid?
        // The carrier may be after a quote prefix. Only scan its first line.
        sourceTextStorage.enumerateAttribute(.hiMarkdownBlockImageGlyph, in: header) { value, carrier, stop in
            guard let image = value as? MarkdownBlockImageGlyph, let layout = image.tableLayout,
                  let frame = textView.blockImageGlyphDrawRect(forCarrierAt: carrier.location), !frame.rect.isEmpty else { return }
            result = ModeTableGrid(firstSourceLine: firstLine, layout: layout, isHeaderless: image.isHeaderlessTable, rect: frame.rect)
            stop.pointee = true
        }
        return result
    }
}

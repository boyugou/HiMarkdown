import AppKit

extension MarkdownTextViewContainer {
    /// A single rendered string for tests and callers that render one window (or the whole
    /// document when `window` is nil).
    func applyRenderedTextStorage(
        _ attributed: NSAttributedString,
        window: NSRange? = nil,
        snapshot: RenderSnapshot,
        previousSnapshot: RenderSnapshot?,
        expansionDocument: ParsedMarkdown? = nil,
        expansionBlocks: [MarkdownBlock]? = nil
    ) {
        applyRenderedTextStorage(
            [RenderedWindow(window: window, attributed: attributed)],
            snapshot: snapshot,
            previousSnapshot: previousSnapshot,
            expansionDocument: expansionDocument,
            expansionBlocks: expansionBlocks
        )
    }

    /// Writes each rendered window into the text storage inside its own editing session. A render
    /// with a nil window is the whole document and replaces the storage's attributes.
    func applyRenderedTextStorage(
        _ rendered: [RenderedWindow],
        snapshot: RenderSnapshot,
        previousSnapshot: RenderSnapshot?,
        expansionDocument: ParsedMarkdown? = nil,
        expansionBlocks: [MarkdownBlock]? = nil
    ) {
        guard let storage = textView.textStorage else {
            return
        }

        let windows = rendered.compactMap(\.window)
        guard windows.count == rendered.count, !windows.isEmpty else {
            guard let attributed = rendered.first?.attributed else { return }
            // Source fidelity is the load-bearing invariant: the renderer adds
            // attributes over the source but never changes characters, so the
            // rendered string must equal the source the snapshot was built from.
            // (It legitimately differs from current storage here — this full
            // replace is also the path that populates storage on a document load.)
            // Assert in debug to catch a future renderer that mutates text, so it
            // can't silently rewrite — and thus save — the document.
            assert(
                attributed.string.utf16.elementsEqual(snapshot.text.utf16),
                "Renderer changed source text: a full-render apply would rewrite the document"
            )
            textView.invalidateLeadingCodePanel(from: storage, to: attributed)
            withRenderingSpellCheckingSuppressed(when: true) {
                assert(storage === sourceTextStorage)
                sourceTextStorage.setRenderedContent(
                    attributed,
                    limitingAttributeInvalidation: snapshot.sourceCodeMode && previousSnapshot?.sourceCodeMode == true
                )
            }
            return
        }

        // Invalidate old manual overlays before replacing attributes. A
        // selection-only render can remove an active math preview while adding
        // the concealed block-math image; after the attributes are replaced,
        // the old preview carrier is no longer enumerable, so its pixels would
        // otherwise remain until a later full redraw.
        let activeMathPreviewCandidateRanges = activeMathPreviewCandidateRanges(
            previousSnapshot: previousSnapshot,
            snapshot: snapshot,
            document: expansionDocument,
            sourceOrderedBlocks: expansionBlocks
        )
        for window in windows {
            textView.invalidateRenderedGlyphOverlays(
                intersectingCharacterRange: window,
                activeMathPreviewCandidateRanges: activeMathPreviewCandidateRanges
            )
        }
        // A math block toggling active/concealed shifts layout and swaps a
        // concealed image for an active preview; on that rare toggle, repaint the
        // whole surface so per-rect invalidation can't leave a ghost.
        let mathToggled = activeMathSetDidToggle(
            previousSnapshot: previousSnapshot, snapshot: snapshot,
            document: expansionDocument, sourceOrderedBlocks: expansionBlocks
        )
        // Suppress spell checking only when TEXT changed since the last
        // render: a purely selection-driven apply (every caret move takes
        // one) must not toggle it — re-enabling schedules a whole-document
        // recheck per keystroke pause and can dismiss correction UI.
        withRenderingSpellCheckingSuppressed(when: textVersion != lastRenderedTextVersion) {
            for piece in rendered {
                if let window = piece.window {
                    // A shared editing session would union distant windows and
                    // make native attribute fixing traverse the text between.
                    storage.beginEditing()
                    applyRenderedAttributes(from: piece.attributed, to: storage, in: window)
                    storage.endEditing()
                }
            }
        }
        if mathToggled { textView.needsDisplay = true }
        // The storage edit only repaints the changed line; repaint the enclosing
        // code panel as a whole so a partial restyle inside a code block does not
        // leave a seam where the redrawn line meets the rest of the panel.
        for window in windows {
            textView.invalidateCodeBlockPanels(intersectingCharacterRange: window)
            textView.invalidateRenderedGlyphOverlays(
                intersectingCharacterRange: window,
                activeMathPreviewCandidateRanges: activeMathPreviewCandidateRanges
            )
        }
    }

    /// Re-enabling spell checking schedules a document recheck, so selection-only
    /// renders leave it untouched. A source edit suppresses it once across all
    /// windows, even though their native storage edits are separate sessions.
    private func withRenderingSpellCheckingSuppressed(
        when suppressesSpellChecking: Bool,
        _ edit: () -> Void
    ) {
        let wasContinuousSpellChecking = suppressesSpellChecking && textView.isContinuousSpellCheckingEnabled
        if wasContinuousSpellChecking {
            textView.isContinuousSpellCheckingEnabled = false
        }

        defer {
            if wasContinuousSpellChecking {
                textView.isContinuousSpellCheckingEnabled = true
            }
        }

        edit()
    }

    private func applyRenderedAttributes(
        from rendered: NSAttributedString,
        to storage: NSTextStorage,
        in range: NSRange
    ) {
        guard range.length > 0 else {
            return
        }

        rendered.enumerateAttributes(in: range) { attributes, runRange, _ in
            storage.setAttributes(attributes, range: runRange)
        }
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }
}

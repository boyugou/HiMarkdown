import AppKit

extension MarkdownTextViewContainer: AsyncRenderedImageObserver {
    func clampedSelectedRanges(_ selectedRanges: [NSValue], for text: String) -> [NSValue] {
        let textLength = (text as NSString).length
        return MarkdownSelectedRangeResolver
            .clampedRanges(from: selectedRanges.map(\.rangeValue), sourceLength: textLength)
            .map { NSValue(range: $0) }
    }

    /// Image-provider closure handed to the renderer so a concealed
    /// ` ```mermaid ` block can draw its rendered diagram. Returns the cached
    /// image for the diagram source (theme/point-size keyed) or nil while an
    /// async render runs; the refresh callback re-renders on completion.
    func mermaidImageProvider() -> (String) -> NSImage? {
        let theme = MermaidDiagramRenderer.Theme.resolve(from: textView.effectiveAppearance)
        let pointSize = CGFloat(renderSettings.bodyFontSize)
        return { source in
            MermaidDiagramRenderer.shared.image(for: source, theme: theme, pointSize: pointSize)
        }
    }

    /// Registers this container so an async Mermaid render that completes paints
    /// the cached diagram in place of the code block. The renderer is a
    /// process-wide singleton fanning out to every registered window, so a
    /// background document still repaints (a single callback slot would be
    /// clobbered by the most recently created window).
    func configureMermaidDiagramRefresh() {
        MermaidDiagramRenderer.shared.addImageObserver(self)
    }

    /// Provider closure the renderer uses to draw `http`/`https` images. Returns
    /// the cached `NSImage` for the URL or nil while an async fetch runs; the
    /// refresh callback re-renders on completion. Returns nil unconditionally
    /// when the `loadsRemoteImages` preference is off, so no network call is made
    /// (the renderer then leaves the image reference as source text).
    func remoteImageProvider() -> ((String) -> NSImage?)? {
        guard renderSettings.loadsRemoteImages else { return nil }
        return { url in
            MarkdownRemoteImageLoader.shared.image(for: url)
        }
    }

    /// Registers this container so an async remote-image fetch that completes
    /// paints the decoded image in place of its source. Mirrors
    /// `configureMermaidDiagramRefresh`: a process-wide singleton fans out to
    /// every registered window.
    func configureRemoteImageRefresh() {
        MarkdownRemoteImageLoader.shared.addImageObserver(self)
    }

    /// Invalidates the last snapshot (which would otherwise short-circuit the
    /// render as unchanged) and reschedules a render so a just-arrived async
    /// image (Mermaid diagram or remote image) gets painted. Skips while a
    /// render is already being applied.
    func asyncRenderedImageDidBecomeAvailable() {
        guard !isApplyingRendering else { return }
        lastRenderedSnapshot = nil
        scheduleMarkdownRendering(preservingSelection: true)
    }

    /// Re-renders after the system appearance (light/dark) changes so baked
    /// attachment images repaint with the new appearance's colors. Dynamic
    /// `NSColor`s on plain text adapt on their own, and math re-tints at draw,
    /// but mermaid diagrams and table grids bake their colors at render time and
    /// would otherwise stay in the previous appearance until the next edit.
    func refreshRenderingForAppearanceChange() {
        guard !isApplyingRendering else { return }
        // The render snapshot gates out an "unchanged" re-render, and the
        // baked-color image caches (table grids, block math) are keyed on
        // content/size, not appearance — both must be cleared so the next render
        // actually re-rasterizes in the new appearance's colors rather than
        // returning the previous appearance's image.
        renderer.invalidateBakedColorImageCaches()
        lastRenderedSnapshot = nil
        scheduleMarkdownRendering(preservingSelection: true)
    }

    /// User-invoked refresh for rendered adjuncts such as active math previews,
    /// concealed block math, Mermaid diagrams, and table/image glyph surfaces.
    /// It intentionally invalidates the render snapshot even when text and
    /// selection are unchanged.
    @objc func refreshRenderedPreviews() {
        guard !isApplyingRendering else { return }
        // Clear remembered Mermaid failures so a refresh re-attempts diagrams that
        // failed transiently (e.g. a render that timed out under load); otherwise
        // they stay blank until their source is edited.
        MermaidDiagramRenderer.shared.retryFailedRenders()
        MathJaxSVGRenderer.shared.retryFailedRenders()
        lastRenderedSnapshot = nil
        scheduleMarkdownRendering(preservingSelection: true)
    }

    static func selectImageURLFromPanel() -> URL? {
        let panel = NSOpenPanel()
        MarkdownImagePanelConfiguration.openImage.apply(to: panel)
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }


    /// Replaces the editor's text with `newText` and synchronously renders
    /// the markdown styling. Use this from non-UI code paths and from tests
    /// that need the rendered attributes available immediately after the
    /// call returns.
    func updateText(_ newText: String) {
        replaceFullText(newText, deferringRender: false)
    }

    /// Replaces the editor's text with `newText` but **schedules** the
    /// markdown styling on the next render-scheduler tick instead of running
    /// it synchronously. Used by the SwiftUI editor view on document-binding
    /// swaps (tab switches), so a click feels instant: a full render of a
    /// very large document costs enough to make tab switches feel sticky
    /// (setAttributedString → fixAttributes → layout-invalidate over the
    /// entire new doc), and the synchronous path blocks the main thread for
    /// that long. Deferring lets the raw text appear immediately and the
    /// styling settle on the next frame. Medium-sized visual documents still
    /// render synchronously so users do not see raw math/table/image source on
    /// first open.
    func updateTextDeferringRender(_ newText: String) {
        replaceFullText(newText, deferringRender: true)
    }

    /// Marks which document session the editor is showing. A NEW session
    /// must never inherit the previous tab's undo history: the text-equality
    /// guard in `replaceFullText` cannot catch two tabs whose texts coincide
    /// (two fresh Untitled tabs), where a redo would replay tab A's typing
    /// into tab B's document.
    func installDocumentSession(_ sessionID: UUID?) {
        guard installedDocumentSessionID != sessionID else { return }
        // A different tab can have byte-identical text and bypass replaceFullText.
        finishOutgoingDocumentInteraction()
        pendingSelectionReveal = nil
        installedDocumentSessionID = sessionID
        pendingEmphasisPair = nil
        textView.undoManager?.removeAllActions()
        // Even two byte-identical tabs must not share a Replace target.
        let selection = textView.selectedRange()
        if scrollView.isFindBarVisible, selection.length > 0 || textView.selectedRanges.count > 1 {
            isApplyingExternalUpdate = true
            defer { isApplyingExternalUpdate = false }
            textView.setSelectedRange(NSRange(location: selection.location, length: 0))
        }
    }

    /// Installs the text WITHOUT any render, for a container that has never
    /// been laid out (`makeNSView`, width 0). Rendering at width 0 is wasted
    /// work — the first `layout()` pass (`renderFirstInWindowPass`) re-renders
    /// everything at the real column width, so the zero-width pass doubled the
    /// full parse+render+setAttributedString cost on every document open.
    /// Headless callers that never lay out (tests, exporters) keep using
    /// `updateText`, which renders synchronously.
    func updateTextAwaitingFirstLayout(_ newText: String) {
        replaceFullText(newText, deferringRender: false, rendersAfterReplacing: false)
    }

    /// Render response to a `documentURL` change. Scheduled, never inline: a
    /// tab switch changes the URL BEFORE the text swap, so an inline render
    /// would style the OUTGOING document (resolving its images against the
    /// incoming directory) and pay the full-render cost the deferred swap
    /// exists to avoid. The scheduled pass reads the post-swap state; a
    /// URL-only change (Save As) re-renders one tick later.
    func scheduleRenderingForDocumentURLChange() {
        scheduleMarkdownRendering(preservingSelection: true)
    }

    private func replaceFullText(_ newText: String, deferringRender: Bool, rendersAfterReplacing: Bool = true) {
        guard !textView.string.isLiterallyEqual(to: newText) else { return }
        // An open cell field's context indexes the OUTGOING document; its
        // later commit would write A's cell into B's text (or be dropped).
        // Cancel it — committing here would route the change into the new
        // binding. Likewise an IME composition's marked range would point
        // into the new document; abort it before the storage swap.
        finishOutgoingDocumentInteraction()
        isApplyingExternalUpdate = true
        defer { isApplyingExternalUpdate = false }
        clearRenderInvalidationState()
        // The last-rendered parse state describes the OUTGOING document. On the
        // deferred-render path a keystroke (or an IME composition suppressing
        // the render) can land before the scheduled render runs; planning a
        // reparse window against the old document's blocks and splicing the old
        // parse into the new text would style this document with the previous
        // one's structure. Dropping the prior parse makes that first edit take
        // the always-correct full-reparse path instead.
        clearLastRenderedParseState()
        let clampedRanges = clampedSelectedRanges(textView.selectedRanges, for: newText)
        let selectedRanges: [NSValue]
        if scrollView.isFindBarVisible, let first = clampedRanges.first {
            // Revert and reload can replace the buffer within the same session.
            // Keep the insertion point while dropping the old Replace target.
            selectedRanges = [NSValue(range: NSRange(location: first.rangeValue.location, length: 0))]
        } else {
            selectedRanges = clampedRanges
        }
        // Let AppKit invalidate its incremental search ranges before replacing
        // the buffer. Assigning string alone leaves the old matches actionable.
        let notifiesFindBar = scrollView.findBarView != nil && textView.shouldChangeText(
            in: NSRange(location: 0, length: textView.string.utf16.count),
            replacementString: newText
        )
        textView.string = newText
        textView.selectedRanges = selectedRanges
        if notifiesFindBar { textView.didChangeText() }
        // This is the external-swap path (tab switch, file load, Revert to Saved,
        // Reopen with Encoding) — never normal typing. The window reuses one text
        // view and undo manager across all document tabs, so a leftover undo
        // stack would replay the previous document's edits (at its offsets) into
        // this one on Cmd-Z, corrupting it. Each swapped-in document begins a
        // fresh, independent editing history.
        textView.undoManager?.removeAllActions()
        guard rendersAfterReplacing else { return }
        if deferringRender, shouldDeferInitialRender(for: newText) {
            scheduleMarkdownRendering(preservingSelection: true)
        } else {
            applyMarkdownRendering(preservingSelection: true)
        }
    }

    private func shouldDeferInitialRender(for text: String) -> Bool {
        (text as NSString).length > 64_000
    }

    private func finishOutgoingDocumentInteraction() {
        cancelTypewriterRecenter()
        headingViewportAnchor = nil
        preservesTypewriterReadingPosition = false
        textView.dismissCodeLanguagePicker()
        textView.dismissLinkEditor()
        textView.dismissTableCellEditor(commit: false)
        textView.commitInputMethodComposition()
        textView.tableToolbar?.isHidden = true
        guard tableContextAvailable else { return }
        tableContextAvailable = false
        // SwiftUI can be installing a new binding and availability callback.
        // Update its menu after that transaction, unless a table has since gained focus.
        DispatchQueue.main.async { [weak self] in
            guard let self, !tableContextAvailable else { return }
            tableContextAvailabilityChanged?(false)
        }
    }
}

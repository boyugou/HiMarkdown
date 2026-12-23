import AppKit

extension MarkdownTextViewContainer: AsyncRenderedImageObserver {
    func clampedSelectedRanges(_ selectedRanges: [NSValue], for text: String) -> [NSValue] {
        let textLength = (text as NSString).length
        return MarkdownSelectedRangeResolver
            .clampedRanges(from: selectedRanges.map(\.rangeValue), sourceLength: textLength)
            .map { NSValue(range: $0) }
    }

    /// Gives the renderer the drawings of ` ```mermaid ` blocks in the look of this page. One that is
    /// missing is drawn, and `asyncRenderedImageDidBecomeAvailable` renders again.
    func diagramProvider() -> (String) -> DiagramPicture? {
        // Most pages have no diagram, and this runs for each key press.
        lazy var look = diagramLook()
        return { source in DiagramRenderer.shared.picture(for: source, look: look) }
    }

    private func diagramLook() -> DiagramLook {
        var look = DiagramLook.paper
        textView.effectiveAppearance.performAsCurrentDrawingAppearance {
            look = DiagramLook(palette: renderSettings.palette, bodyFontSize: renderSettings.bodyFontSize)
        }
        return look
    }

    /// The renderer serves the whole app, so a document in the background learns of its diagrams too.
    func configureDiagramRefresh() {
        DiagramRenderer.observers.add(self)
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
    /// `configureDiagramRefresh`: a process-wide singleton fans out to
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
        DiagramRenderer.shared.forgetFailures()
        MathJaxSVGRenderer.shared.retryFailedRenders()
        localImages.revalidatePreviews()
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
    func updateTextDeferringRender(_ newText: String, relocatingFrom previousURL: URL? = nil) {
        replaceFullText(newText, deferringRender: true, relocatingFrom: previousURL)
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

    private func replaceFullText(
        _ newText: String, deferringRender: Bool, rendersAfterReplacing: Bool = true,
        relocatingFrom previousURL: URL? = nil
    ) {
        let changesSource = !textView.string.isLiterallyEqual(to: newText)
        let changesTab = isChangingDocumentTab
        guard changesSource || changesTab else { return }
        // The binding still holds the stable source while AppKit displays
        // marked text. Its echo must not replace that in-progress candidate.
        if !changesTab, textView.hasMarkedText(),
           textView.sourceBeforeComposition?.isLiterallyEqual(to: newText) == true { return }

        isApplyingExternalUpdate = true
        defer { isApplyingExternalUpdate = false }
        if !changesTab { finishOutgoingDocumentInteraction() }

        let saved = (activeEditorTab?.presentation).flatMap { $0.source.isLiterallyEqual(to: newText) ? $0 : nil }
        // A document from another window or the last launch brings its place with it.
        let brought = changesTab && saved == nil ? documentPositions?.take(for: installedDocumentSessionID) : nil
        var selection = changesTab
            ? saved?.ranges ?? brought?.ranges ?? [NSValue(range: NSRange(location: 0, length: 0))]
            : textView.selectedRanges
        if !changesTab, let previousURL, let documentURL, previousURL != documentURL,
           let relocated = MarkdownRelativeReferenceRebaser.selectionAfterRebase(
               selection.map(\.rangeValue), in: textView.string, matching: newText,
               from: previousURL, to: documentURL, syntaxOptions: syntaxOptions
           ) {
            selection = relocated.map { NSValue(range: $0) }
        }
        let affinity = changesTab ? saved?.affinity ?? .downstream : textView.selectionAffinity
        let clampedRanges = clampedSelectedRanges(selection, for: newText)
        let selectedRanges: [NSValue]
        if scrollView.isFindBarVisible, let first = clampedRanges.first {
            // A find match from another buffer must never become a Replace target.
            selectedRanges = [NSValue(range: NSRange(location: first.rangeValue.location, length: 0))]
        } else {
            selectedRanges = clampedRanges
        }

        let manager = textView.undoManager
        if !changesTab || saved == nil { manager?.removeAllActions() }
        if changesSource {
            clearRenderInvalidationState()
            // Until the next render a keystroke must not reparse a slice
            // against the old document's cached blocks.
            clearLastRenderedParseState()
            manager?.disableUndoRegistration()
            let notifiesFindBar = scrollView.findBarView != nil && textView.shouldChangeText(
                in: NSRange(location: 0, length: sourceTextStorage.length),
                replacementString: newText
            )
            if saved != nil {
                // Restore a known buffer without letting AppKit reset its
                // retained native undo registrations via NSTextView.string.
                let attributes = sourceCodeMode
                    ? renderer.sourceTypingAttributes(gutterWidth: 0)
                    : renderer.bodyTypingAttributes
                sourceTextStorage.replaceCharacters(
                    in: NSRange(location: 0, length: sourceTextStorage.length),
                    with: NSAttributedString(string: newText, attributes: attributes)
                )
            } else {
                textView.string = newText
            }
            if notifiesFindBar { textView.didChangeText() }
            manager?.enableUndoRegistration()
            textView.invalidateSourceLineNumbers()
            textView.needsDisplay = true
        }
        textView.setSelectedRanges(selectedRanges, affinity: affinity, stillSelecting: false)
        if changesTab {
            isChangingDocumentTab = false
            footnoteHistory = saved?.footnoteHistory ?? .init()
            activeEditorTab?.presentation = nil
            scrollToTabViewportOrigin(saved?.viewport.origin ?? .zero)
            if let viewport = saved?.viewport ?? brought?.viewport {
                pendingDocumentViewport = (textVersion, viewport)
            }
        } else {
            pendingDocumentViewport = nil
        }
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

    func finishOutgoingDocumentInteraction() {
        cancelLinkedHeading()
        writingViewportAnchor = nil
        textView.dismissCodeLanguagePicker()
        textView.dismissLinkEditor()
        textView.dismissTableCellEditor(commit: false)
        textView.formattedComposition = nil
        textView.commitInputMethodComposition()
        cancelTypewriterRecenter()
        preservesTypewriterReadingPosition = false
        textView.tableToolbar?.clearAnchor()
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

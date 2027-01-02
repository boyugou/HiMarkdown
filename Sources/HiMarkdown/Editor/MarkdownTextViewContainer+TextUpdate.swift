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

    /// Where the renderer gets `http`/`https` images. The first request for one
    /// starts to load it, and the page is drawn again when it is there. Nil if
    /// the `loadsRemoteImages` preference is off, so that nothing is loaded.
    func remoteImageProvider() -> ((String) -> RemotePicture)? {
        guard renderSettings.loadsRemoteImages else { return nil }
        return { MarkdownRemoteImageLoader.shared.picture(for: $0) }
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
        // Moving focus during a command can synchronously update the SwiftUI
        // view before the command publishes its text. Replaying the old model
        // would erase the edit and clear Undo. A different document or an
        // actual external replacement still goes through.
        if !isChangingDocumentTab, let edit = structuredEditStart, edit.version != textVersion,
           edit.source.isLiterallyEqual(to: newText) { return }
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

        let last = changesTab ? activeEditorTab?.presentation : nil
        let saved = last.flatMap { $0.source.isLiterallyEqual(to: newText) ? $0 : nil }
        // A document from another window or the last launch brings its place with it.
        let brought = changesTab && saved == nil ? documentPositions?.take(for: installedDocumentSessionID) : nil
        // The text can have changed while another tab was in front.
        var selection = changesTab
            ? saved?.ranges ?? last.map { Self.ranges($0.ranges, of: $0.source, in: newText) }
                ?? brought?.ranges ?? [NSValue(range: NSRange(location: 0, length: 0))]
            : textView.selectedRanges
        if !changesTab {
            var relocated: [NSRange]?
            if let previousURL, let documentURL, previousURL != documentURL {
                relocated = MarkdownRelativeReferenceRebaser.selectionAfterRebase(
                    selection.map(\.rangeValue), in: textView.string, matching: newText,
                    from: previousURL, to: documentURL, syntaxOptions: syntaxOptions
                )
            }
            selection = relocated?.map { NSValue(range: $0) }
                ?? Self.ranges(selection, of: textView.string, in: newText)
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
            navigatedBlockEdge = sourceCodeMode ? nil : saved?.navigatedBlockEdge
            activeEditorTab?.presentation = nil
            scrollToTabViewportOrigin(saved?.viewport.origin ?? .zero)
            let moved = last.map { EditorTabViewport(origin: .zero, anchor: $0.viewport.anchor, layout: nil) }
            if let viewport = saved?.viewport ?? moved ?? brought?.viewport {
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

    /// The same places in a new version of the text.
    private static func ranges(_ ranges: [NSValue], of old: String, in new: String) -> [NSValue] {
        guard !old.isLiterallyEqual(to: new) else { return ranges }
        let replacements = TextMerge.replacements(from: old, to: new)
        return ranges.map { NSValue(range: TextMerge.selection($0.rangeValue, after: replacements)) }
    }

    /// The addresses of links in the document of this tab have changed. That can be undone like
    /// everything else in the text, and what somebody has done before stays undoable, too.
    /// Returns false if the editor has another text.
    func updateLinks(from old: String, to new: String, in sessionID: UUID) -> Bool {
        guard installedDocumentSessionID == sessionID, !isChangingDocumentTab, textView.isEditable,
              textView.string.isLiterallyEqual(to: old) else { return false }
        let replacements = TextMerge.replacements(from: old, to: new)
        guard !replacements.isEmpty else { return true }
        let caret = singleSelectedRange() ?? textView.selectedRange()
        applyStructuredReplacements(
            replacements.map { (range: $0.range, replacement: $0.text) },
            selectedRangeAfterEdit: TextMerge.selection(caret, after: replacements), actionName: "Update Links"
        )
        return textView.string.isLiterallyEqual(to: new)
    }

    private func shouldDeferInitialRender(for text: String) -> Bool {
        (text as NSString).length > 64_000
    }

    func finishOutgoingDocumentInteraction() {
        cancelWorkspaceReveal()
        writingViewportAnchor = nil
        textView.dismissCodeLanguagePicker()
        textView.dismissLinkEditor()
        textView.wikilinkNames.completion.reset()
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

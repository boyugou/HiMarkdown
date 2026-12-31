import AppKit
import MarkdownRender

extension MarkdownTextViewContainer {
    func scheduleMarkdownRendering(preservingSelection: Bool) {
        renderScheduler.requestRender { [weak self] in
            self?.applyMarkdownRendering(preservingSelection: preservingSelection)
        }
    }

    func renderAfterSelectionChange() {
        guard !isApplyingRendering else { return }
        if tableSelectionChangesPresentation() || selectionChangeTouchesMathBlock() {
            applyMarkdownRendering(preservingSelection: true)
        } else {
            scheduleMarkdownRendering(preservingSelection: true)
        }
    }

    func renderAfterTextChange(at location: Int) {
        guard !sourceCodeMode, !textView.hasMarkedText(),
              renderAwaitsProcessedEdit
              || (textView.selectedRange().location > location
                  && MarkdownAttributeRenderer.proseAfterInline(at: location, in: sourceTextStorage) != nil)
              || headingPrefixChanged(at: textView.selectedRange().location)
              || renderer.needsImmediateATXHeadingRender(at: location, in: sourceTextStorage)
              || renderer.needsImmediateThematicBreakExit(at: location, in: sourceTextStorage)
              || (!isApplyingStructuredEdit && orderedListCommitmentChanged(at: location)) else {
            scheduleMarkdownRendering(preservingSelection: true)
            return
        }
        applyMarkdownRendering(preservingSelection: true)
    }

    private func orderedListCommitmentChanged(at location: Int) -> Bool {
        let storage = sourceTextStorage
        guard location > 0, location <= storage.length else { return false }
        let delimiter = location - 1
        let character = storage.character(at: delimiter)
        guard character == 0x2E || character == 0x29 else { return false }
        let wasCommitted = storage.attribute(.hiMarkdownOrderedListDelimiter, at: delimiter, effectiveRange: nil) != nil
        let next = location < storage.length ? storage.character(at: location) : 0
        let hasSeparatorSpace = next == 0x20 || next == 0x09
        guard wasCommitted != hasSeparatorSpace else { return false }
        if wasCommitted { return true }
        return orderedListMarker(endingAt: location, in: storage.string as NSString) != nil
    }

    func orderedListMarker(endingAt location: Int, in source: NSString) -> MarkdownListMarkerGeometry? {
        guard location > 0, location <= source.length else { return nil }
        let delimiter = location - 1
        let character = source.character(at: delimiter)
        guard character == 0x2E || character == 0x29, !caretIsInLiteralTypingContext(location) else { return nil }
        var start = 0
        var end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: delimiter, length: 0))
        let quote = MarkdownBlockquote.markerRun(atLineStart: start, in: source)
        let markerStart = NSMaxRange(quote.range)
        guard markerStart < end,
              let marker = MarkdownListMarkerGeometry(
                  in: source,
                  line: NSRange(location: markerStart, length: end - markerStart)
              ),
              marker.numberRange.map(NSMaxRange) == delimiter else { return nil }
        return marker
    }

    func applyMarkdownRendering(preservingSelection: Bool, restoringTableCellAt: Int? = nil) {
        guard !isApplyingRendering else { return }
        guard !isApplyingExternalUpdate || preservingSelection else { return }
        guard !textView.hasMarkedText() else { return }

        guard !sourceTextStorage.isProcessingEdit else {
            // `textDidChange` follows a key press. Other edits get the scheduled render.
            renderAwaitsProcessedEdit = true
            scheduleMarkdownRendering(preservingSelection: preservingSelection)
            return
        }
        renderAwaitsProcessedEdit = false

        isApplyingRendering = true
        let previousSnapshot = lastRenderedSnapshot
        let textChanged = textVersion != lastRenderedTextVersion
        let heldCell = tableCellOnPage()
        defer {
            refreshActiveTableCellLayout(previousSettings: previousSnapshot?.renderSettings)
            if let heldCell { putBack(heldCell) }
            scrollView.restoreScrollerReflow(in: self)
            restoreDocumentTabViewport()
            isApplyingRendering = false
            // The command can move the caret several screens away. Reveal it
            // after the new text has been styled and laid out.
            if let reveal = pendingSelectionReveal {
                pendingSelectionReveal = nil
                if reveal.version == textVersion, textView.selectedRange() == reveal.selection, isActiveEditor {
                    if typewriterMode {
                        recenterCursorIfNeeded()
                    } else {
                        textView.scrollRangeToVisible(reveal.selection)
                    }
                }
            }
            scheduleWorkspaceRevealAfterRender()
        }

        updateTextContainerInset()

        let selectedRanges = clampedSelectedRanges(textView.selectedRanges, for: textView.string)
        // The field editor owns selection while a cell is open. A background
        // document selection must not expose pipe source under the live field.
        // On Undo, paint the grid before opening the restored field as well.
        let cellField = textView.activeTableCellField
        let drawsDocumentSelection = cellField == nil && restoringTableCellAt == nil
        let activeRanges = drawsDocumentSelection ? selectedRanges.map(\.rangeValue) : []
        // The grid is drawn at its carrier. Use the same focus target while undo
        // paints the grid and after it reopens the native field.
        let tableCarrier = focusMode ? textView.focusedTableCarrier(for: cellField) ?? restoringTableCellAt : nil
        let tableFocusRange = tableCarrier.map { NSRange(location: $0, length: 0) }
        let imageBaseURL = documentURL?.deletingLastPathComponent()
        let renderWidth = currentTextColumnWidth()
        let snapshot = RenderSnapshot(
            text: textView.string,
            width: renderWidth,
            activeRanges: activeRanges,
            tableFocusRange: tableFocusRange,
            imageBaseURL: imageBaseURL,
            renderSettings: renderSettings,
            syntaxOptions: syntaxOptions,
            sourceCodeMode: sourceCodeMode,
            focusMode: focusMode,
            activeLineHighlight: activeLineHighlightEnabled
        )
        // Short-circuit a no-op render only when there is genuinely nothing to
        // do. If a reparse is pending (e.g. an edit marked a full reparse but
        // then produced a snapshot identical to the last — an edit reverted
        // within the debounce window), proceed so the parse actually runs;
        // otherwise the pending work is silently dropped and the block cache
        // left stale.
        let headingAnchor = currentWritingViewportAnchor()
        let hasPendingReparseWork = pendingReparseRange != nil || pendingForceFullReparse
        let updatesImagePreviews = localImages.hasPendingPreviewUpdate
        guard renderSnapshotChanged(snapshot, comparedTo: lastRenderedSnapshot)
            || hasPendingReparseWork || updatesImagePreviews else {
            if textView.selectedRanges != selectedRanges {
                textView.selectedRanges = selectedRanges
            }
            consumePendingReparseRange()
            if localImages.reportedSessionID != installedDocumentSessionID {
                reportLocalImageAccessAfterRendering()
            }
            if let headingAnchor { restoreModeViewportAnchor(headingAnchor) }
            return
        }

        // Selection-driven render (caret moved, text unchanged): AppKit just
        // scrolled the caret visible on the key press, so if the reveal's
        // rewrap pushes it out, restoring visibility afterward is safe.
        // Edits/resizes are excluded — no pre-apply layout is ever forced.
        let isSelectionDrivenRender = !textChanged && previousSnapshot?.activeRanges != snapshot.activeRanges
        let followsTypewriterCaret = !isApplyingExternalUpdate && !preservesTypewriterReadingPosition
            && typewriterInsertionIsCentered()
        let globalReflow = previousSnapshot.map {
            $0.sourceCodeMode == snapshot.sourceCodeMode
                && ($0.width != snapshot.width || $0.renderSettings != snapshot.renderSettings)
        } ?? false
        // A read scroll can overtake an edit's debounced render. Hold the
        // visible source line across that render just as for a global restyle.
        let keepsReadingAnchor = typewriterMode && !followsTypewriterCaret && !isApplyingExternalUpdate
            && (globalReflow || preservesTypewriterReadingPosition)
        let keepsImageReflowAnchor = updatesImagePreviews && !isApplyingExternalUpdate
            && scrollView.contentView.bounds.minY > 0
        // Focus has moved into a table cell or to another control. TextKit can
        // report a shorter document until the restyled text is laid out again,
        // which would push the page up near its end.
        let hasFocusInText = isActiveEditor && !textView.isWorkingInTableCell
        let keepsUnfocusedAnchor = !textChanged && !globalReflow && !hasFocusInText && !isApplyingExternalUpdate
            && previousSnapshot?.sourceCodeMode == snapshot.sourceCodeMode && scrollView.contentView.bounds.minY > 0
        let readingAnchor = headingAnchor ?? (keepsReadingAnchor || keepsImageReflowAnchor || keepsUnfocusedAnchor
            ? captureModeViewportAnchor(prefersInsertion: keepsImageReflowAnchor && isActiveEditor)
            : nil)
        localImages.hasPendingPreviewUpdate = false
        localImages.encounteredDenial = false
        localImages.usedURLs.removeAll(keepingCapacity: true)
        // Tables and other drawn blocks resolve their colors while they render,
        // and the app can be light while the system is dark.
        var output: RenderOutput?
        textView.effectiveAppearance.performAsCurrentDrawingAppearance {
            output = buildRenderedTextStorage(
                snapshot: snapshot,
                activeRanges: activeRanges,
                imageBaseURL: imageBaseURL,
                previousSnapshot: previousSnapshot,
                updatesImagePreviews: updatesImagePreviews
            )
        }
        guard let renderOutput = output else { return }
        if renderOutput.rendered.contains(where: { $0.window == nil }) {
            localImages.forgetUnusedPreviews()
        }
        applyRenderedTextStorage(
            renderOutput.rendered,
            snapshot: snapshot,
            previousSnapshot: previousSnapshot,
            expansionDocument: renderOutput.document,
            expansionBlocks: renderOutput.reparseBlocks
        )
        reportLocalImageAccessAfterRendering()
        lastRenderedSnapshot = snapshot
        lastRenderedTextVersion = textVersion
        commitRenderedParseState(
            document: renderOutput.document,
            reparseBlocks: renderOutput.reparseBlocks,
            sourceOrderedSpans: renderOutput.sourceOrderedSpans,
            incrementalWindow: renderOutput.incrementalWindow
        )
        consumePendingReparseRange()

        if textView.selectedRanges != selectedRanges {
            textView.selectedRanges = selectedRanges
        }

        updateEmptyLineTypingAttributes()
        presentHeadingDraft(in: activeRanges)
        if textChanged { layoutCaretAfterParagraphSeparator(activeRanges: activeRanges) }
        refreshTaskContextAfterRendering()
        refreshFormatAvailabilityAfterRendering()
        textView.scheduleTableOfContentsHoverRefresh()

        // A reveal can rewrap the caret's line (a long concealed URL tail
        // growing from 0.01 pt to full size), pushing the caret out of the
        // viewport AFTER AppKit's own key-press scroll already ran.
        if let readingAnchor {
            // The place of a table is an estimate until the text above it has its layout.
            let needsLayout = globalReflow || textView.isWorkingInTableCell
            restoreModeViewportAnchor(readingAnchor, ensuringLayout: needsLayout)
        } else if followsTypewriterCaret {
            if globalReflow { ensureLayoutThroughSourceLocation(textView.selectedRange().location) }
            recenterCursorIfNeeded()
        } else if !typewriterMode, isSelectionDrivenRender, !textView.isWorkingInTableCell,
                  textView.window?.firstResponder === textView,
                  activeRanges.count == 1, activeRanges[0].length == 0, !caretIsVisibleInViewport() {
            textView.scrollRangeToVisible(activeRanges[0])
        }
    }

    /// The extra line fragment at EOF has no character to carry the next
    /// paragraph's attributes. Supply them before the first insertion so both
    /// the native caret and the inserted text use the rendered line geometry.
    func updateEmptyLineTypingAttributes() {
        let length = sourceTextStorage.length
        guard textView.selectedRanges.count == 1, textView.selectedRange() == NSRange(location: length, length: 0),
              !textView.hasMarkedText(), length == 0 || textView.string.last?.isNewline == true else { return }

        if sourceCodeMode {
            textView.typingAttributes = renderer.sourceTypingAttributes(gutterWidth: 0)
        } else if length == 0
            || lastRenderedTextVersion == textVersion && MarkdownFinalLine
            .startsBodyText(after: lastRenderedReparseBlocks ?? []) {
            textView.typingAttributes = renderer.lastLineTypingAttributes(
                after: length == 0 ? [] : lastRenderedReparseBlocks ?? [], in: textView.string as NSString
            )
        }
    }

    /// A compressed separator can leave TextKit's next insertion line with an
    /// estimated Y until the preceding paragraph's layout is materialized.
    private func layoutCaretAfterParagraphSeparator(activeRanges: [NSRange]) {
        guard !sourceCodeMode, isActiveEditor,
              activeRanges.count == 1, let caret = activeRanges.first, caret.length == 0 else { return }
        let bodyStart = sourceTextStorage.lineStart(containing: caret.location)
        guard bodyStart > 0,
              sourceTextStorage
                  .attribute(.hiMarkdownParagraphSeparatorBlank, at: bodyStart - 1, effectiveRange: nil) != nil else {
            return
        }

        // Materialize the preceding paragraph's end, the separator, and the
        // start of the writing line. Keep the rest of the layout lazy.
        let separatorStart = sourceTextStorage.lineStart(containing: bodyStart - 1)
        let start = max(0, separatorStart - 1)
        let end = min(bodyStart + 1, sourceTextStorage.length)
        textView.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: start, length: end - start))
    }

    /// Whether the caret's line fragment intersects the visible rect.
    /// False without a window: headless containers have no viewport, and
    /// the glyph query would force layout mid-render.
    private func caretIsVisibleInViewport() -> Bool {
        guard textView.window != nil,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return false }
        let caret = textView.selectedRange()
        guard caret.length == 0 else { return false }
        let glyphRange = layoutManager.glyphRange(
            forCharacterRange: NSRange(
                location: min(caret.location, max(0, (textView.string as NSString).length - 1)),
                length: 0
            ),
            actualCharacterRange: nil
        )
        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textView.textContainerOrigin.x
        rect.origin.y += textView.textContainerOrigin.y
        if rect.height == 0 { rect.size.height = 1 }
        if rect.width == 0 { rect.size.width = 1 }
        return textView.visibleRect.intersects(rect)
    }

    private func commitRenderedParseState(
        document: ParsedMarkdown?,
        reparseBlocks: [MarkdownBlock]?,
        sourceOrderedSpans: [MarkdownSpan]?,
        incrementalWindow: IncrementalDerivedWindow?
    ) {
        isCommittingRenderedParseState = true
        lastRenderedReparseBlocks = reparseBlocks
        lastRenderedSourceOrderedSpans = sourceOrderedSpans
        lastRenderedDocument = document
        isCommittingRenderedParseState = false
        refreshLastRenderedDerivedState(
            document: document,
            sourceOrderedBlocks: reparseBlocks,
            sourceOrderedSpans: sourceOrderedSpans,
            incrementalWindow: incrementalWindow
        )
    }

    private func renderSnapshotChanged(_ snapshot: RenderSnapshot, comparedTo previous: RenderSnapshot?) -> Bool {
        guard let previous else { return true }
        guard snapshot.width == previous.width,
              snapshot.imageBaseURL == previous.imageBaseURL,
              snapshot.renderSettings == previous.renderSettings,
              snapshot.syntaxOptions == previous.syntaxOptions,
              snapshot.sourceCodeMode == previous.sourceCodeMode,
              snapshot.focusMode == previous.focusMode,
              snapshot.activeLineHighlight == previous.activeLineHighlight else {
            return true
        }
        if !snapshot.sourceCodeMode,
           snapshot.activeRanges != previous.activeRanges || snapshot.tableFocusRange != previous.tableFocusRange {
            return true
        }

        // Editing can drop native attributes even if a second edit restores
        // the same source bytes before the next paint.
        return lastRenderedTextVersion != textVersion
    }

    private struct RenderOutput {
        let rendered: [RenderedWindow]
        let document: ParsedMarkdown?
        let reparseBlocks: [MarkdownBlock]?
        let sourceOrderedSpans: [MarkdownSpan]?
        let incrementalWindow: IncrementalDerivedWindow?
    }

    private func selectionChangeTouchesMathBlock() -> Bool {
        guard let previous = lastRenderedSnapshot,
              lastRenderedTextVersion == textVersion,
              lastRenderedContainsMathBlock else {
            return false
        }

        let sourceLength = (textView.string as NSString).length
        let fullRange = NSRange(location: 0, length: sourceLength)
        let currentRanges = clampedSelectedRanges(textView.selectedRanges, for: textView.string).map(\.rangeValue)
        let probes = (previous.activeRanges + currentRanges).map {
            $0.clamped(to: fullRange).zeroLengthProbeRange
        }
        guard let firstProbeLocation = probes.map(\.location).min(),
              let lastProbeLocation = probes.map(\.upperBound).max() else {
            return false
        }

        let blocks = lastRenderedReparseBlocks ?? lastRenderedDocument.map {
            MarkdownReparseWindowPlanner.sourceOrderedBlocks($0.blocks)
        } ?? []
        for block in blocks {
            if block.sourceRange.location > lastProbeLocation {
                break
            }
            guard block.kind == .mathBlock,
                  block.sourceRange.upperBound >= firstProbeLocation else {
                continue
            }
            let mathRange = block.sourceRange.clamped(to: fullRange)
            if probes.contains(where: { mathRange.intersectsOrTouches($0) }) {
                return true
            }
        }
        return false
    }

    private func buildRenderedTextStorage(
        snapshot: RenderSnapshot,
        activeRanges: [NSRange],
        imageBaseURL: URL?,
        previousSnapshot: RenderSnapshot?,
        updatesImagePreviews: Bool
    ) -> RenderOutput {
        if sourceCodeMode {
            return RenderOutput(
                rendered: [RenderedWindow(
                    window: nil,
                    attributed: renderer.sourceHighlighting(textView.string, gutterWidth: 0)
                )],
                document: nil,
                reparseBlocks: nil,
                sourceOrderedSpans: nil,
                incrementalWindow: nil
            )
        }

        let resolution = resolveParseAndNestedSpans(for: snapshot, previousSnapshot: previousSnapshot)
        // An asset can occur anywhere in the document, independent of the
        // active paragraph. Restyle the images against the existing parse.
        // So can a formula that uses a command defined elsewhere.
        let mathDefinitionsChanged = renderer.updateMathDefinitions(for: resolution.document)
        // Resolve the document's image root (front-matter `root-url`) per render
        // — it tracks the live text, so it can't live on the long-lived renderer
        // instance. localImageURL reads it to resolve `/`-rooted image paths.
        let previousImageRoot = renderer.imageRootURL
        renderer.imageRootURL = MarkdownImageRootURL.resolved(forSource: textView.string, documentBaseURL: imageBaseURL)
        let previousFootnotes = renderer.footnotes ?? .none
        let footnotes = MarkdownFootnotes(in: resolution.document)
        renderer.footnotes = footnotes
        let windows = resolution.recomputedWholesale || updatesImagePreviews || mathDefinitionsChanged
            || renderer.imageRootURL != previousImageRoot
            ? nil
            : partialRenderWindows(
                previousSnapshot: previousSnapshot,
                snapshot: snapshot,
                expansionDocument: resolution.document,
                expansionBlocks: resolution.reparseBlocks,
                dependents: footnotes.places(
                    changedFrom: previousFootnotes, blocks: resolution.reparseBlocks,
                    spans: resolution.sourceOrderedSpans, in: resolution.document.source as NSString
                )
            )
        // Render block content (tables, images, math) to the text COLUMN width
        // — where text actually wraps — not the full view width. With a centered
        // or inset column the view can be far wider, so fitting to `bounds.width`
        // left tables narrower than the text and could oversize images.
        let contentColumnWidth = snapshot.width
        let literalTableCaret = self.literalTableCaret(in: activeRanges, resolution: resolution)
        func render(window: NSRange?) -> NSAttributedString {
            renderer.render(
                document: resolution.document,
                width: contentColumnWidth,
                activeRanges: activeRanges,
                imageBaseURL: imageBaseURL,
                focusMode: snapshot.focusMode,
                focusRanges: snapshot.tableFocusRange.map { [$0] },
                activeLineHighlight: activeLineHighlightEnabled,
                nestedEmphasisSpans: resolution.nestedEmphasis,
                nestedLinkSpans: resolution.nestedLinks,
                sourceOrderedNestedEmphasisSpans: resolution.sourceOrderedNestedEmphasis,
                sourceOrderedNestedLinkSpans: resolution.sourceOrderedNestedLinks,
                linkedImageSpans: resolution.linkedImages,
                sourceOrderedLinkedImageSpans: resolution.sourceOrderedLinkedImages,
                restrictedTo: window,
                sourceOrderedBlocks: resolution.reparseBlocks,
                sourceOrderedSpans: resolution.sourceOrderedSpans,
                sourceOrderedBlockIndex: resolution.blockIndex,
                sourceOrderedSpanIndex: resolution.spanIndex,
                diagramProvider: diagramProvider(),
                literalTableCaret: literalTableCaret,
                forTextStorage: true
            )
        }
        // One render per window, or one over everything when the windows cover nearly all of it;
        // the parse above is shared, so far-apart windows cost one pass each over their own text.
        let rendered: [RenderedWindow]
        if let windows {
            if rendersWindowsIndividually(windows, sourceLength: (snapshot.text as NSString).length) {
                rendered = windows.map { RenderedWindow(window: $0, attributed: render(window: $0)) }
            } else {
                let everything = render(window: nil)
                rendered = windows.map { RenderedWindow(window: $0, attributed: everything) }
            }
        } else {
            rendered = [RenderedWindow(window: nil, attributed: render(window: nil))]
        }
        lastRenderedNestedEmphasisSpans = resolution.nestedEmphasis
        lastRenderedBlockIndex = resolution.blockIndex
        lastRenderedSpanIndex = resolution.spanIndex
        lastRenderedNestedLinkSpans = resolution.nestedLinks
        lastRenderedSourceOrderedNestedEmphasisSpans = resolution.sourceOrderedNestedEmphasis
        lastRenderedSourceOrderedNestedLinkSpans = resolution.sourceOrderedNestedLinks
        lastRenderedLinkedImages = resolution.linkedImages
        lastRenderedSourceOrderedLinkedImages = resolution.sourceOrderedLinkedImages
        return RenderOutput(
            rendered: rendered,
            document: resolution.document,
            reparseBlocks: resolution.reparseBlocks,
            sourceOrderedSpans: resolution.sourceOrderedSpans,
            incrementalWindow: resolution.incrementalWindow
        )
    }
}

private extension NSRange {
    var upperBound: Int {
        location + length
    }

    var zeroLengthProbeRange: NSRange {
        NSRange(location: location, length: 0)
    }

    func intersectsOrTouches(_ other: NSRange) -> Bool {
        location <= other.upperBound && other.location <= upperBound
    }
}

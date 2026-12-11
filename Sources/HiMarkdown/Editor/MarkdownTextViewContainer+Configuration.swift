import AppKit

extension MarkdownTextViewContainer {
    func refreshRenderer() {
        renderer = MarkdownAttributeRenderer(
            settings: renderSettings,
            syntaxOptions: syntaxOptions,
            remoteImageProvider: remoteImageProvider()
        )
        configureLocalImageLoading()
        applyThemedTextViewColors()
    }

    func configureTextView() {
        configureLocalImageLoading()
        textView.isRichText = false
        textView.importsGraphics = false
        textView.registerForDraggedTypes([.fileURL, .png, .tiff])
        textView.allowsUndo = true
        configureStructuredSelectionUndo()
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.placeholderText = L("Start writing in Markdown…")
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.drawsBackground = false
        textView.textContainerInset = Self.defaultTextInset
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.heightTracksTextView = false
        textView.textContainer?.lineFragmentPadding = 0

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleTextViewSelectionDidChange(_:)),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )

        // The storage delegate bumps textVersion on every character edit
        // (typing, undo, redo, cut, paste, programmatic) — the reliable hook
        // that closes the version-tracking holes left by NSTextViewDelegate.
        let tracker = MarkdownTextStorageEditTracker(container: self)
        textView.textStorage?.delegate = tracker
        textStorageEditTracker = tracker
    }

    func configureScrollView() {
        scrollView.contentView = MarkdownWritingClipView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        // Pinch performs canvas magnification — scaling the rendered surface to
        // inspect a region (a dense diagram, a wide figure) WITHOUT reflowing the
        // text. Clamped to [1, 4] so the natural layout is the floor; it never
        // shrinks below 1. Distinct from font-size zoom (⌘=/⌘-/⌘-scroll), which
        // changes the reading size and re-wraps. See `magnify(with:)`. The
        // gesture-zoom preference and Reduce Motion gate it (see
        // `MarkdownTextView.canvasMagnificationAllowed`); `magnify(with:)` keeps
        // `allowsMagnification` in sync for runtime toggles.
        scrollView.allowsMagnification = MarkdownTextView.canvasMagnificationAllowed()
        scrollView.minMagnification = 1.0
        scrollView.maxMagnification = 4.0
        // Layer backing lets the compositor scale the canvas without rerunning
        // the WYSIWYG overlay draw pipeline on every pinch tick. Stable document
        // geometry also prevents reflow during zoom; bitmap blocks rerasterize
        // once at settle through `canvasMagnificationDidSettle`.
        scrollView.wantsLayer = true
        scrollView.documentView = textView
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewWillStartLiveScroll(_:)),
            name: NSScrollView.willStartLiveScrollNotification,
            object: scrollView
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewDidLiveScroll(_:)),
            name: NSScrollView.didLiveScrollNotification,
            object: scrollView
        )
        scrollView.onMagnificationWillChange = { [weak self] magnification in
            if magnification > 1 { self?.pinCanvasWidth() }
        }
        scrollView.onMagnificationDidChange = { [weak self] in
            self?.syncTextContainerWidthToMagnification()
            self?.updateLayoutForViewportWidthChange()
        }
        // Native gestures can drive the scroll view independently of the
        // public setters. Prepare before the first tick, including smart zoom.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewWillStartLiveMagnify(_:)),
            name: NSScrollView.willStartLiveMagnifyNotification,
            object: scrollView
        )
        // Re-rasterize bitmap blocks (table grids) crisply once a live pinch
        // settles. Driven off the scroll view's own gesture end rather than a
        // `magnify(with:)` phase so it fires whether the responder or the scroll
        // view's recognizer drove the zoom.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewDidEndLiveMagnify(_:)),
            name: NSScrollView.didEndLiveMagnifyNotification,
            object: scrollView
        )
        // Keep the canvas pinned while magnified, then restore ordinary width
        // tracking at 1x. Clip bounds shrink with zoom; their width is not the
        // document's wrap width. These notifications also cover native changes
        // that do not go through the public magnification setters.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewContentGeometryChanged(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        // A scroller style/visibility change changes the clip frame even when
        // its bounds notification arrived before tiling had finished.
        scrollView.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleScrollViewContentGeometryChanged(_:)),
            name: NSView.frameDidChangeNotification,
            object: scrollView.contentView
        )

        addSubview(scrollView)
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }

    @objc private func handleTextViewSelectionDidChange(_ notification: Notification) {
        guard notification.object as? MarkdownTextView === textView else { return }
        // A structured edit installs its final selection against newly edited
        // source while the attributes still describe the previous layout.
        // Normalizing or re-rendering that intermediate selection can send the
        // caret into a different item before the scheduled reparse runs.
        guard !isApplyingRendering, !isApplyingExternalUpdate, !isApplyingStructuredEdit else { return }
        pendingDocumentViewport = nil
        if let writingViewportAnchor, writingViewportAnchor.selection != singleSelectedRange() {
            self.writingViewportAnchor = nil
        }
        if let pair = pendingEmphasisPair, singleSelectedRange() != pair.caret {
            pendingEmphasisPair = nil
        }
        if textView.normalizeParagraphSeparatorCaretIfNeeded() { return }
        updateEmptyLineTypingAttributes()
        renderAfterSelectionChange()
    }

    @objc private func handleScrollViewWillStartLiveScroll(_ notification: Notification) {
        pendingDocumentViewport = nil
        writingViewportAnchor = nil
        scrollView.discardScrollerReflow()
        guard typewriterMode else { return }
        (scrollView.contentView as? MarkdownWritingClipView)?.discardDeferredReadingOrigin()
        cancelTypewriterRecenter()
        preservesTypewriterReadingPosition = true
    }

    @objc private func handleScrollViewDidLiveScroll(_ notification: Notification) {
        // Record deliberate scrolling while the cell is focused. Split views can
        // reset the scroll origin before the editor receives a width change.
        rememberTableCellViewport(revealingInsertionLine: false)
    }

    @objc private func handleScrollViewDidEndLiveMagnify(_ notification: Notification) {
        isLiveMagnifying = false
        syncTextContainerWidthToMagnification()
        updateLayoutForViewportWidthChange()
        canvasMagnificationDidSettle(scrollView.magnification)
    }

    @objc private func handleScrollViewWillStartLiveMagnify(_ notification: Notification) {
        guard scrollView.allowsMagnification else { return }
        writingViewportAnchor = nil
        isLiveMagnifying = true
        pinCanvasWidth()
    }

    @objc private func handleScrollViewContentGeometryChanged(_ notification: Notification) {
        syncTextContainerWidthToMagnification()
        updateLayoutForViewportWidthChange()
        textView.refreshTableOfContentsHover()
        textView.tableToolbar?.updateViewport(textView.visibleRect)
    }
}

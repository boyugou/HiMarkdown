import AppKit

extension MarkdownTextViewContainer {
    func followHeading(_ fragment: String, in document: ParsedMarkdown) -> Bool {
        guard let heading = MarkdownHeadingAnchor.heading(
            forDestination: fragment, in: document, source: document.source
        ) else { return false }
        navigateToHeading(heading.sourceRange)
        return true
    }

    func scheduleWorkspaceReveal(_ request: WorkspaceRevealRequest?) {
        let matchingRequest = request?.isPending(for: installedDocumentSessionID) == true ? request : nil
        guard matchingRequest !== pendingWorkspaceReveal else { return }
        cancelWorkspaceReveal()
        if matchingRequest != nil { textView.cancelPendingTableCellOpen() }
        pendingWorkspaceReveal = matchingRequest
        scheduleWorkspaceRevealAfterRender()
    }

    func cancelWorkspaceReveal() {
        pendingWorkspaceReveal?.cancel()
        pendingWorkspaceReveal = nil
    }

    /// Wait for the installed document's render before resolving a destination.
    /// A deferred tab switch already pays for one full parse on its next
    /// render, and the reveal can reuse that document.
    func scheduleWorkspaceRevealAfterRender() {
        guard let request = pendingWorkspaceReveal,
              lastRenderedTextVersion == textVersion || textView.hasMarkedText() else { return }
        DispatchQueue.main.async { [weak self, weak request] in
            guard let self, let request, self.pendingWorkspaceReveal === request else { return }
            self.resolveWorkspaceReveal()
        }
    }

    /// A keystroke or paste can arrive before the deferred render. Settle
    /// navigation before AppKit chooses the range that input should replace.
    func resolveWorkspaceRevealBeforeInput() -> Bool {
        guard let request = pendingWorkspaceReveal,
              request.isPending(for: installedDocumentSessionID) else { return true }
        resolveWorkspaceReveal(beforeInput: true)
        return request.sessionID == installedDocumentSessionID
            && !request.isPending(for: installedDocumentSessionID) && !request.didMissSearch
    }

    @discardableResult
    func resolveWorkspaceReveal(beforeInput: Bool = false) -> Bool {
        guard window != nil, bounds.width > 0,
              let request = pendingWorkspaceReveal,
              lastRenderedTextVersion == textVersion || beforeInput || textView.hasMarkedText() else { return false }
        pendingWorkspaceReveal = nil
        guard let destination = request.take(for: installedDocumentSessionID) else { return false }

        // The renderer waits for composition to finish. Waiting for it first
        // can leave this request stuck until the next keystroke in the draft.
        confirmComposition()
        textView.dismissTableCellEditor(commit: true)
        guard installedDocumentSessionID == request.sessionID else { return false }
        if lastRenderedTextVersion != textVersion {
            applyMarkdownRendering(preservingSelection: true)
        }

        switch destination {
        case .heading(let fragment):
            return followHeading(fragment, in: currentParsedDocument(source: textView.string))
        case .search(let match):
            guard let range = match.selection(in: textView.string) else {
                // A restored tab can still have an unrelated word selected.
                // Never leave it armed for a replacement meant for this hit.
                let selection = textView.selectedRange()
                if selection.length > 0 || textView.selectedRanges.count > 1 {
                    textView.setSelectedRange(NSRange(location: selection.location, length: 0))
                }
                request.didMissSearch = true
                return false
            }
            writingViewportAnchor = nil
            scrollToRange(range, selectsRange: true)
            return true
        }
    }
}

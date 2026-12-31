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
        guard let request = pendingWorkspaceReveal, lastRenderedTextVersion == textVersion else { return }
        DispatchQueue.main.async { [weak self, weak request] in
            guard let self, let request, self.pendingWorkspaceReveal === request else { return }
            self.resolveWorkspaceReveal()
        }
    }

    /// A keystroke or paste can arrive before the deferred render. Settle
    /// navigation before AppKit chooses the range that input should replace.
    func resolveWorkspaceRevealBeforeInput() {
        guard pendingWorkspaceReveal?.isPending(for: installedDocumentSessionID) == true else { return }
        if lastRenderedTextVersion != textVersion {
            applyMarkdownRendering(preservingSelection: true)
        }
        resolveWorkspaceReveal()
    }

    @discardableResult
    func resolveWorkspaceReveal() -> Bool {
        guard window != nil, bounds.width > 0, lastRenderedTextVersion == textVersion,
              let request = pendingWorkspaceReveal else { return false }
        pendingWorkspaceReveal = nil
        guard let destination = request.take(for: installedDocumentSessionID) else { return false }
        switch destination {
        case .heading(let fragment):
            return followHeading(fragment, in: currentParsedDocument(source: textView.string))
        case .search(let match):
            textView.commitInputMethodComposition()
            textView.dismissTableCellEditor(commit: true)
            guard installedDocumentSessionID == request.sessionID,
                  let range = match.selection(in: textView.string) else { return false }
            writingViewportAnchor = nil
            scrollToRange(range, selectsRange: true)
            return true
        }
    }
}

import AppKit

extension MarkdownTextViewContainer {
    func followHeading(_ fragment: String, in document: ParsedMarkdown) -> Bool {
        guard let heading = MarkdownHeadingAnchor.heading(
            forDestination: fragment, in: document, source: document.source
        ) else { return false }
        navigateToHeading(heading.sourceRange)
        return true
    }

    func scheduleLinkedHeading(_ request: WorkspaceHeadingReveal?) {
        let matchingRequest = request?.isPending(for: installedDocumentSessionID) == true ? request : nil
        guard matchingRequest !== pendingLinkedHeading else { return }
        cancelLinkedHeading()
        pendingLinkedHeading = matchingRequest
        scheduleLinkedHeadingAfterRender()
    }

    func cancelLinkedHeading() {
        pendingLinkedHeading?.cancel()
        pendingLinkedHeading = nil
    }

    /// Wait for the installed document's render before resolving a heading.
    /// A deferred tab switch already pays for one full parse on its next
    /// render, and the reveal can reuse that document.
    func scheduleLinkedHeadingAfterRender() {
        guard let request = pendingLinkedHeading, lastRenderedTextVersion == textVersion else { return }
        DispatchQueue.main.async { [weak self, weak request] in
            guard let self, let request, self.pendingLinkedHeading === request else { return }
            self.revealPendingLinkedHeading()
        }
    }

    /// A keystroke or paste can arrive before the deferred render. Settle
    /// the link before AppKit chooses the range that input should replace.
    func revealLinkedHeadingBeforeInput() {
        guard pendingLinkedHeading?.isPending(for: installedDocumentSessionID) == true else { return }
        if lastRenderedTextVersion != textVersion {
            applyMarkdownRendering(preservingSelection: true)
        }
        revealPendingLinkedHeading()
    }

    @discardableResult
    func revealPendingLinkedHeading() -> Bool {
        guard window != nil, bounds.width > 0, lastRenderedTextVersion == textVersion,
              let request = pendingLinkedHeading else { return false }
        pendingLinkedHeading = nil
        guard let fragment = request.take(for: installedDocumentSessionID) else { return false }
        return followHeading(fragment, in: currentParsedDocument(source: textView.string))
    }
}

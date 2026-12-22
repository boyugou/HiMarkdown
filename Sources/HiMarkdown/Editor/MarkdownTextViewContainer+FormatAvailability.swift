import AppKit

/// Formatting commands run only where they produce the formatting they name.
/// Menus read the same answer, so an unavailable command is also dimmed.
extension MarkdownTextViewContainer {
    func allowsFormat(_ command: MarkdownFormatCommand) -> Bool {
        guard let selection = singleSelectedRange() else { return false }
        return currentFormatAvailability(for: selection)?.allows(command) == true
    }

    func currentFormatAvailability(for selection: NSRange) -> MarkdownFormatAvailability? {
        let source = textView.string as NSString
        if lastRenderedTextVersion == textVersion, let blocks = lastRenderedReparseBlocks {
            return MarkdownFormatAvailability(
                selection: selection, source: source, sourceOrderedBlocks: blocks, blockIndex: lastRenderedBlockIndex
            )
        }
        let document = currentParsedDocument(source: source as String)
        return MarkdownFormatAvailability(
            selection: selection, source: source,
            sourceOrderedBlocks: MarkdownReparseWindowPlanner.sourceOrderedBlocks(document.blocks)
        )
    }

    /// Everything the menus show about the caret's surroundings.
    func updateCommandContextForCurrentSelection() {
        updateTaskContextAvailabilityForCurrentSelection()
        updateCodeBlockContextAvailabilityForCurrentSelection()
        updateFormatAvailability()
    }

    /// Between a keystroke and its render the menus keep the previous answer.
    /// Parsing the whole document for them would slow typing down.
    private func updateFormatAvailability() {
        guard let availability = renderedFormatAvailability(), availability != formatAvailability else { return }
        formatAvailability = availability
        formatAvailabilityChanged?(availability)
    }

    func refreshFormatAvailabilityAfterRendering() {
        guard let availability = renderedFormatAvailability(), availability != formatAvailability else { return }
        DispatchQueue.main.async { [weak self] in self?.updateFormatAvailability() }
    }

    private func renderedFormatAvailability() -> MarkdownFormatAvailability? {
        guard lastRenderedTextVersion == textVersion, lastRenderedReparseBlocks != nil,
              let selection = singleSelectedRange() else { return nil }
        return currentFormatAvailability(for: selection)
    }
}

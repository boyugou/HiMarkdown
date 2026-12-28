import AppKit

extension MarkdownTextViewContainer {
    func configureCommandObservers() {
        let center = NotificationCenter.default
        configureFormattingCommandObservers(center)
        configureTableCommandObservers(center)
        configureNavigationCommandObservers(center)
        configureClipboardCommandObservers(center)
        configureExportCommandObservers(center)
    }

    private func configureFormattingCommandObservers(_ center: NotificationCenter) {
        observe(center, .applyHiMarkdownStrong, #selector(applyStrongStyle))
        observe(center, .commitHiMarkdownPendingEditorEdits, #selector(commitPendingEditorEdits(_:)))
        observe(center, .hiMarkdownTextCheckingChanged, #selector(applyTextCheckingOptions))
        observe(center, .applyHiMarkdownBlockquote, #selector(applyBlockquoteStyle))
        observe(center, .applyHiMarkdownAlert, #selector(applyAlertStyle(_:)))
        observe(center, .applyHiMarkdownEmphasis, #selector(applyEmphasisStyle))
        observe(center, .applyHiMarkdownCode, #selector(applyCodeStyle))
        observe(center, .applyHiMarkdownCodeBlock, #selector(applyCodeBlockStyle))
        observe(center, .applyHiMarkdownInlineMath, #selector(applyInlineMathStyle))
        observe(center, .applyHiMarkdownMathBlock, #selector(applyMathBlockStyle))
        observe(center, .refreshHiMarkdownRenderedPreviews, #selector(refreshRenderedPreviews))
        observe(center, .applyHiMarkdownHeading, #selector(applyHeadingStyle(_:)))
        observe(center, .promoteHiMarkdownHeading, #selector(promoteHeading))
        observe(center, .demoteHiMarkdownHeading, #selector(demoteHeading))
        observe(center, .applyHiMarkdownLink, #selector(applyLinkStyle))
        observe(center, .applyHiMarkdownWikilink, #selector(applyWikilinkStyle))
        observe(center, .applyHiMarkdownHTMLComment, #selector(applyHTMLCommentStyle))
        observe(center, .openHiMarkdownLink, #selector(openCurrentLink))
        observe(center, .applyHiMarkdownImage, #selector(applyImageStyle))
        observe(center, .insertHiMarkdownImageFile, #selector(insertImageFileReference))
        observe(center, .applyHiMarkdownThematicBreak, #selector(applyThematicBreakStyle))
        observe(center, .applyHiMarkdownHardLineBreak, #selector(applyHardLineBreakStyle))
        observe(center, .applyHiMarkdownFootnote, #selector(applyFootnoteStyle))
        observe(center, .applyHiMarkdownUnorderedList, #selector(applyUnorderedListStyle))
        observe(center, .applyHiMarkdownOrderedList, #selector(applyOrderedListStyle))
        observe(center, .applyHiMarkdownTaskList, #selector(applyTaskListStyle))
        observe(center, .toggleHiMarkdownTaskCheckbox, #selector(toggleTaskCheckboxAtCaret))
        observe(center, .increaseHiMarkdownIndent, #selector(increaseIndent))
        observe(center, .decreaseHiMarkdownIndent, #selector(decreaseIndent))
        observe(center, .applyHiMarkdownStrikethrough, #selector(applyStrikethroughStyle))
        observe(center, .applyHiMarkdownUnderline, #selector(applyUnderlineStyle))
        observe(center, .applyHiMarkdownHighlight, #selector(applyHighlightStyle))
        observe(center, .clearHiMarkdownFormatting, #selector(clearFormatting))
    }

    private func configureTableCommandObservers(_ center: NotificationCenter) {
        observe(center, .insertHiMarkdownTable, #selector(insertTableScaffold))
        observe(center, .insertHiMarkdownTableRowAbove, #selector(insertTableRowAbove))
        observe(center, .insertHiMarkdownTableRowBelow, #selector(insertTableRowBelow))
        observe(center, .insertHiMarkdownTableColumnLeft, #selector(insertTableColumnLeft))
        observe(center, .insertHiMarkdownTableColumnRight, #selector(insertTableColumnRight))
        observe(center, .deleteHiMarkdownTableRow, #selector(deleteTableRow))
        observe(center, .deleteHiMarkdownTableColumn, #selector(deleteTableColumn))
        observe(center, .moveHiMarkdownTableRowUp, #selector(moveTableRowUp))
        observe(center, .moveHiMarkdownTableRowDown, #selector(moveTableRowDown))
        observe(center, .moveHiMarkdownTableColumnLeft, #selector(moveTableColumnLeft))
        observe(center, .moveHiMarkdownTableColumnRight, #selector(moveTableColumnRight))
        observe(center, .alignHiMarkdownTableColumnLeft, #selector(alignTableColumnLeft))
        observe(center, .alignHiMarkdownTableColumnCenter, #selector(alignTableColumnCenter))
        observe(center, .alignHiMarkdownTableColumnRight, #selector(alignTableColumnRight))
        observe(center, .clearHiMarkdownTableColumnAlignment, #selector(clearTableColumnAlignment))
        observe(center, .reflowHiMarkdownTable, #selector(reflowTable))
        observe(center, .sortHiMarkdownTableColumnAscending, #selector(sortTableColumnAscending))
        observe(center, .sortHiMarkdownTableColumnDescending, #selector(sortTableColumnDescending))
    }

    private func configureNavigationCommandObservers(_ center: NotificationCenter) {
        observe(center, .scrollToHiMarkdownRange, #selector(handleScrollToRange(_:)))
        observe(center, .consumeHiMarkdownPendingReveal, #selector(handleConsumePendingReveal))
        observe(center, .moveHiMarkdownSectionUp, #selector(handleMoveSectionUp(_:)))
        observe(center, .moveHiMarkdownSectionDown, #selector(handleMoveSectionDown(_:)))
        observe(center, .goToHiMarkdownLine, #selector(handleGoToLine(_:)))
        observe(center, .selectHiMarkdownLine, #selector(selectCurrentLine))
        observe(center, .selectHiMarkdownWord, #selector(selectCurrentWord))
        observe(center, .selectHiMarkdownParagraph, #selector(selectCurrentParagraph))
        observe(center, .duplicateHiMarkdownLine, #selector(duplicateCurrentLine))
        observe(center, .deleteHiMarkdownLine, #selector(deleteCurrentLine))
        observe(center, .moveHiMarkdownLineUp, #selector(moveCurrentLineUp))
        observe(center, .moveHiMarkdownLineDown, #selector(moveCurrentLineDown))
        observe(center, .sortHiMarkdownLinesAscending, #selector(sortSelectedLinesAscending))
        observe(center, .sortHiMarkdownLinesDescending, #selector(sortSelectedLinesDescending))
        observe(center, .jumpToPreviousHiMarkdownHeading, #selector(jumpToPreviousHeading))
        observe(center, .jumpToNextHiMarkdownHeading, #selector(jumpToNextHeading))
    }

    private func configureClipboardCommandObservers(_ center: NotificationCenter) {
        observe(center, .copyHiMarkdownAsPlainText, #selector(copyAsPlainText))
        observe(center, .copyHiMarkdownAsHTML, #selector(copyAsHTML))
        observe(center, .copyHiMarkdownAsHTMLCode, #selector(copyAsHTMLCode))
        observe(center, .copyHiMarkdownCodeBlock, #selector(copyCodeBlock))
        observe(center, .pasteHiMarkdownAsPlainText, #selector(pasteAsPlainText))
        observe(center, .copyHiMarkdownFilePath, #selector(copyFilePath))
        observe(center, .revealHiMarkdownFileInFinder, #selector(revealFileInFinder))
        observe(center, .shareHiMarkdownDocument, #selector(shareFile))
    }

    private func configureExportCommandObservers(_ center: NotificationCenter) {
        observe(center, .exportHiMarkdownAsHTML, #selector(exportAsHTML))
        observe(center, .exportHiMarkdownAsHTMLNoStyles, #selector(exportAsHTMLWithoutStyles))
        observe(center, .exportHiMarkdownAsPDF, #selector(exportAsPDF))
        observe(center, .exportHiMarkdownAsRTF, #selector(exportAsRTF))
        observe(center, .exportHiMarkdownAsDOCX, #selector(exportAsDOCX))
        observe(center, .exportHiMarkdownAsPNG, #selector(exportAsPNG))
        observe(center, .exportHiMarkdownAsEPUB, #selector(exportAsEPUB))
        observe(center, .printHiMarkdownDocument, #selector(printDocument))
        observeNewDocumentFocusAvailability()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name, _ selector: Selector) {
        center.addObserver(self, selector: selector, name: name, object: nil)
    }
}

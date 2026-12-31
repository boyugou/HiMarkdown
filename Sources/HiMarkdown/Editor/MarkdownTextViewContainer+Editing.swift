import AppKit

extension MarkdownTextViewContainer {
    func applyReturnEdit(in selectedRange: NSRange) -> Bool {
        if let paragraph = writingParagraph(in: selectedRange), singleSelectedRange() == selectedRange {
            applyWritingParagraph(paragraph)
            applyMarkdownRendering(preservingSelection: true)
            return true
        }
        // Front matter is verbatim metadata: a YAML sequence line (`- swift`)
        // must not trigger Markdown list continuation.
        guard !locationIsInLeadingFrontMatter(selectedRange.location) else { return false }
        guard singleSelectedRange() == selectedRange,
              let returnEdit = MarkdownBlockEditor.returnEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ) else {
            return false
        }
        let edit = replacingPendingEmphasisCloser(in: returnEdit, selection: selectedRange)
        applyLineTransition(edit, at: selectedRange)
        return true
    }

    private func applyLineTransition(_ edit: MarkdownBlockEdit, at selectedRange: NSRange) {
        let source = textView.string as NSString
        let lineRange = source.lineRange(for: NSRange(location: min(selectedRange.location, source.length), length: 0))
        let quoteRun = MarkdownBlockquote.markerRun(atLineStart: lineRange.location, in: source)
        let lineText = source.substring(with: lineRange)
        // Continuing or exiting an ordered item shifts the numbers of the items
        // below it; renumber the run so the literal markers stay sequential, with
        // the structural edit and the renumber as one undo step. A quoted
        // ordered item (`> 1.`) counts: the quote continuation maintains the
        // list and the renumber pass understands quote prefixes.
        let unquotedLine = quoteRun.depth > 0
            ? source.substring(with: NSRange(
                location: NSMaxRange(quoteRun.range),
                length: NSMaxRange(lineRange) - NSMaxRange(quoteRun.range)
            ))
            : lineText
        // Return in or behind the code that an item consists of starts the next item as well.
        let lines = [unquotedLine] + edit.replacementString.components(separatedBy: .newlines)
        let isOrderedContext = lines.contains { MarkdownBlockMarkerParser.orderedListMarker(in: $0) != nil }

        if isOrderedContext {
            applyRenumberedEdit(edit)
        } else {
            apply(edit)
        }

        // The caret needs the new marker or paragraph style as soon as Return
        // finishes, after any sibling numbers and offsets have been updated.
        let isBulletContext = lines.contains { MarkdownBlockMarkerParser.unorderedListMarker(in: $0) != nil }
        if !sourceCodeMode, quoteRun.depth > 0 || isBulletContext || isOrderedContext {
            applyMarkdownRendering(preservingSelection: true)
            textView.scrollRangeToVisible(textView.selectedRange())
        }
    }

    /// Return in a plain paragraph (or heading) creates a paragraph break — a
    /// blank line — so the rendered surface reads like a WYSIWYG editor where one
    /// Enter starts a new paragraph, instead of inserting a single `\n` soft
    /// break that renders as a space. Restricted to rendered mode and to prose
    /// blocks; lists/blockquotes/code/math/tables keep their own Return handling
    /// (which runs first via `applyReturnEdit`), and source mode stays literal.
    func applyParagraphBreakReturnEdit(in selectedRange: NSRange, requiresInlineFormatting: Bool = false) -> Bool {
        guard !sourceCodeMode,
              singleSelectedRange() == selectedRange,
              caretIsInProseBlock(at: selectedRange.location),
              let edit = MarkdownBlockEditor.paragraphBreakReturnEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ) else {
            return false
        }

        if let split = inlineParagraphBreak(in: selectedRange) {
            let replacement = replacingPendingEmphasisCloser(in: split, selection: selectedRange)
            applyStructuredReplacements(
                [(range: replacement.replacementRange, replacement: replacement.replacementString)],
                selectedRangeAfterEdit: replacement.selectedRangeAfterEdit, revealsSelectionAfterEdit: true
            )
        } else {
            guard !requiresInlineFormatting else { return false }
            apply(replacingPendingEmphasisCloser(in: edit, selection: selectedRange))
        }
        // Render synchronously rather than on the debounced path. A paragraph
        // break reflows the surrounding text; on the debounced path the new
        // layout lands a frame after the keystroke, which reads as a flicker.
        applyMarkdownRendering(preservingSelection: true)
        return true
    }

    func applyFinishBlockEdit(in selectedRange: NSRange) -> Bool {
        guard singleSelectedRange() == selectedRange,
              let edit = MarkdownBlockEditor.finishBlockEdit(
                  text: textView.string,
                  selectedRange: selectedRange,
                  document: currentParsedDocument(source: textView.string)
              ) else {
            return false
        }

        apply(edit, actionName: "Finish Block")
        return true
    }

    func applyIndentationEdit(_ direction: MarkdownBlockIndentationDirection) -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              !caretIsInLiteralTypingContext(selectedRange.location),
              let edit = MarkdownBlockEditor.indentationEdit(
                  text: textView.string,
                  selectedRange: selectedRange,
                  direction: direction
              ) else {
            return false
        }

        // Re-indenting can move an item between an outer and a nested ordered run;
        // renumber both so their literal markers stay sequential, as one undo step.
        applyRenumberedEdit(edit, actionName: direction == .indent ? "Indent" : "Outdent")
        return true
    }

    /// Indents/outdents the selected lines when they lie inside a fenced code
    /// block (Tab / Shift+Tab). Returns false otherwise so the caller can fall
    /// back to default Tab handling.
    func applyCodeBlockIndentEdit(_ direction: MarkdownBlockIndentationDirection) -> Bool {
        guard let selectedRange = singleSelectedRange(),
              let edit = MarkdownCodeBlockIndentEdit.edit(
                  text: textView.string,
                  selectedRange: selectedRange,
                  direction: direction,
                  syntaxOptions: syntaxOptions
              ) else {
            return false
        }

        apply(edit, actionName: direction == .indent ? "Indent" : "Outdent")
        return true
    }

    func applyHardLineBreakEdit() -> Bool {
        guard !isApplyingStructuredEdit, !textView.hasMarkedText(),
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.hardLineBreakEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ) else {
            return false
        }

        if replaceFormattedSelection(in: edit.replacementRange, with: edit.replacementString, revealSelection: true) {
            return true
        }
        apply(edit)
        return true
    }

    func applyHardLineBreakBackwardDeletionEdit() -> Bool {
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.hardLineBreakBackwardDeletionEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ), !currentParsedDocument(source: textView.string).overlapsLiteralSource(edit.replacementRange) else {
            return false
        }

        apply(edit)
        return true
    }

    /// Backspace at a list item's content start: outdent if nested, else remove
    /// the marker (-> plain line). Ordered-list contexts are renumbered so the
    /// remaining markers stay canonical.
    func applyListMarkerBackspaceEdit() -> Bool {
        // Source Code Mode edits raw text: backspace is a literal character
        // delete there, not a structural marker outdent/removal.
        guard !sourceCodeMode,
              let selectedRange = singleSelectedRange(),
              let edit = MarkdownBlockEditor.listMarkerBackspaceEdit(
                  text: textView.string,
                  selectedRange: selectedRange
              ), !isLiteralTaskMarker(edit.replacementRange) else {
            return false
        }

        let source = textView.string as NSString
        let lineRange = source.lineRange(for: NSRange(location: selectedRange.location, length: 0))
        var lineEnd = NSMaxRange(lineRange)
        while lineEnd > lineRange.location {
            let c = source.character(at: lineEnd - 1)
            if c == 0x0A || c == 0x0D { lineEnd -= 1 } else { break }
        }
        let quote = MarkdownBlockquote.markerRun(atLineStart: lineRange.location, in: source)
        let start = NSMaxRange(quote.range)
        let line = source.substring(with: NSRange(location: start, length: lineEnd - start))
        let isOrdered = MarkdownBlockMarkerParser.orderedListMarker(in: line) != nil

        if isOrdered {
            applyRenumberedEdit(edit)
        } else {
            apply(edit)
        }
        return true
    }

    func applyCodeFenceCloser(_ marker: String, replacing replacementRange: NSRange) -> Bool {
        guard !sourceCodeMode, !isApplyingStructuredEdit, let selection = singleSelectedRange(),
              replacementRange.location == NSNotFound || replacementRange == selection else { return false }
        let source = textView.string
        guard let edit = MarkdownBlockEditor.codeFenceClosingEdit(
            text: source, selectedRange: selection, marker: marker,
            document: { self.currentParsedDocument(source: source) }
        ) else { return false }
        applyLineTransition(edit, at: selection)
        return true
    }

    func applyPairedDelimiterTypingEdit(delimiter: String, replacementRange: NSRange) -> Bool {
        guard MarkdownPairedDelimiterTyping.handles(delimiter), EditorPreferences.autoPairDelimiters() else {
            return false
        }
        let sourceLength = (textView.string as NSString).length
        let selectedRange: NSRange
        if replacementRange.location == NSNotFound {
            guard let currentSelection = singleSelectedRange() else {
                return false
            }
            selectedRange = currentSelection
        } else {
            selectedRange = replacementRange
        }
        // Don't auto-pair the emphasis delimiters inside math: LaTeX never uses
        // `**`/`__`, so the auto-inserted second `*`/`_` is purely an unwanted
        // extra character (`*` is multiplication, `_` a subscript). Brackets and
        // quotes still pair — math uses balanced `()`/`[]`/`{}` and string-like
        // delimiters. Code is intentionally left pairing (it can legitimately
        // want `**`, e.g. an exponent or a Markdown sample).
        if delimiter == "*" || delimiter == "_",
           locationIsInMath(selectedRange.location) {
            return false
        }
        // Quote auto-pairing defers to Smart Punctuation in prose. With the
        // preference on and a caret outside any literal (code/math) region, a
        // typed `"`/`'` should become a single directional curly quote (produced
        // downstream by `applySmartPunctuationEdit`), not a straight `""`/`''`
        // pair — so returning false lets that path run. Inside a literal region
        // Smart Punctuation stays literal, so straight pairing still applies; a
        // non-empty selection is always wrapped (a directional quote can't wrap a
        // run), so only a bare caret defers.
        if selectedRange.length == 0,
           delimiter == "\"" || delimiter == "'",
           UserDefaults.standard.bool(forKey: EditorPreferences.smartPunctuationKey),
           !caretIsInLiteralTypingContext(selectedRange.location) {
            return false
        }
        guard MarkdownSelectionRangeValidator.isValid(selectedRange, sourceLength: sourceLength),
              let plan = MarkdownPairedDelimiterTyping.plan(
                  text: textView.string,
                  selectedRange: selectedRange,
                  delimiter: delimiter,
                  emphasisPair: pendingEmphasisPair
              ) else {
            return false
        }

        applyDelimiterTypingPlan(plan)
        return true
    }

    func applyDelimiterTypingPlan(_ plan: MarkdownPairedDelimiterTyping.Plan) {
        apply(plan.edit)
        pendingEmphasisPair = plan.emphasisPair
    }

    func applyEmphasisPairWhitespaceEdit(_ whitespace: String, replacementRange: NSRange) -> Bool {
        guard let pair = pendingEmphasisPair else { return false }
        let selectedRange: NSRange
        if replacementRange.location == NSNotFound {
            guard let currentSelection = singleSelectedRange() else { return false }
            selectedRange = currentSelection
        } else {
            selectedRange = replacementRange
        }
        guard let edit = pair.whitespaceEdit(
            in: textView.string,
            selection: selectedRange,
            whitespace: whitespace
        ) else {
            return false
        }
        apply(edit)
        return true
    }

    private func replacingPendingEmphasisCloser(in edit: MarkdownBlockEdit, selection: NSRange) -> MarkdownBlockEdit {
        pendingEmphasisPair?.returnEdit(in: textView.string, selection: selection, applying: edit) ?? edit
    }

    func applySingleReturnOverPendingEmphasisPair(in selection: NSRange) -> Bool {
        guard let edit = pendingEmphasisPair?.lineBreakEdit(in: textView.string, selection: selection)
        else { return false }
        apply(edit)
        return true
    }

    func toggleTaskListCompletion(at characterLocation: Int) -> Bool {
        let source = textView.string
        guard let edit = MarkdownBlockEditor.taskListCompletionEdit(
            text: source,
            characterLocation: characterLocation
        ), !isLiteralTaskMarker(edit.replacementRange) else {
            return false
        }

        // Preserve the caret where it was rather than moving it into the task
        // line. Entering the line would reveal its raw `- [x]` source (the
        // checkbox glyph becomes literal text) and reflow everything below —
        // the visible "jump" when clicking a checkbox. Toggling `[ ]`↔`[x]` is
        // length-neutral, so the prior selection stays valid and the line stays
        // rendered; only the checkbox state (and the done strikethrough) flips.
        let preservedSelection = textView.selectedRange()
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: preservedSelection,
            actionName: "Toggle Task",
            preservesScrollOrigin: true
        )
        return true
    }

    func toggleTaskListCompletionOnCurrentLine(at characterLocation: Int) -> Bool {
        let source = textView.string
        guard let edit = MarkdownBlockEditor.taskListCompletionEditOnLine(
                  text: source,
                  characterLocation: characterLocation
              ),
              !isLiteralTaskMarker(edit.replacementRange) else {
            return false
        }

        let preservedSelection = textView.selectedRange()
        apply(
            replacementString: edit.replacementString,
            replacementRange: edit.replacementRange,
            selectedRangeAfterEdit: preservedSelection,
            actionName: "Toggle Task",
            preservesScrollOrigin: true
        )
        return true
    }

    func openLink(at characterLocation: Int) -> Bool {
        let source = textView.string
        let document = currentParsedDocument(source: source)

        // Footnote reference ↔ definition: jump to the counterpart in-document.
        if let target = MarkdownFootnoteNavigation.counterpartLocation(
            in: document, source: source, characterLocation: characterLocation, history: &footnoteHistory
        ) {
            scrollToRange(NSRange(location: target, length: 0))
            return true
        }

        let nestedLinks = lastRenderedTextVersion == textVersion ? lastRenderedNestedLinkSpans : nil
        if let destination = MarkdownLinkActivationResolver.destination(
            in: document, characterLocation: characterLocation, nestedLinks: nestedLinks
        ), let target = MarkdownLinkActivationResolver.target(forDestination: destination, documentURL: documentURL) {
            switch target {
            case .heading(let fragment):
                return followHeading(fragment, in: document)
            case .localFile(let url, let fragment):
                if MarkdownLinkActivationResolver.launchesCode(url) {
                    revealDocumentInFinder([url])
                } else if let fragment, url == documentURL?.standardizedFileURL {
                    _ = followHeading(fragment, in: document)
                } else if openLocalDocumentLink?(url, fragment) != true {
                    openURL(url)
                }
                return true
            case .external(let url):
                openURL(url)
                return true
            }
        }

        // The window knows the folder that has the page.
        if canFollowWikilinks,
           let link = MarkdownWikilink(in: document, at: characterLocation, nestedLinks: nestedLinks) {
            if link.path.isEmpty, let heading = link.heading { return followHeading(heading, in: document) }
            folderLinks?.follow(link)
            return true
        }

        // A `#hashtag` click searches the workspace folder for the tag.
        if let tag = MarkdownHashtagResolver.tag(in: document, characterLocation: characterLocation) {
            folderLinks?.search(tag)
            return true
        }

        return false
    }

    /// A page is looked for beside the document or in the folder of the sidebar.
    var canFollowWikilinks: Bool { documentURL != nil || workspaceImageAccess?.folderURL != nil }

    func currentParsedDocument(source: String) -> ParsedMarkdown {
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion {
            return document
        }
        return renderer.parse(source)
    }

    func singleSelectedRange() -> NSRange? {
        let ranges = textView.selectedRanges.map(\.rangeValue)
        return MarkdownSelectedRangeResolver.singleRange(
            from: ranges,
            sourceLength: (textView.string as NSString).length
        )
    }
}

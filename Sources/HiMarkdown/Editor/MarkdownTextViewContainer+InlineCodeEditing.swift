import AppKit

extension MarkdownTextViewContainer {
    func inlineCodeSpans(touching selection: NSRange, includingEdges: Bool = false) -> [MarkdownSpan] {
        guard !sourceCodeMode else { return [] }
        let spans: [MarkdownSpan]
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion,
           lastRenderedSnapshot?.syntaxOptions == syntaxOptions {
            let ordered = lastRenderedSourceOrderedSpans ?? document.spans
            let indices = lastRenderedSpanIndex?.candidateIndices(touching: selection) ?? ordered.indices
            spans = Array(ordered[indices])
        } else {
            let source = textView.string as NSString
            let line = source.lineRange(for: selection)
            let hasRenderedCode = selection.location < sourceTextStorage.length
                && sourceTextStorage
                .attribute(.hiMarkdownInlineCode, at: selection.location, effectiveRange: nil) != nil
            guard source.range(of: "`", options: [], range: line).location != NSNotFound
                || hasRenderedCode else { return [] }
            spans = resolveCurrentSourceParse(previousOptions: lastRenderedSnapshot?.syntaxOptions).state.document.spans
        }
        return spans.filter {
            $0.kind == .code
                && ($0.contentRange.location >= sourceTextStorage.length
                    || sourceTextStorage.attribute(
                        .hiMarkdownCodeBlock,
                        at: $0.contentRange.location,
                        effectiveRange: nil
                    ) == nil)
                && (MarkdownInlineCodeEdit.touches(selection, span: $0)
                    || includingEdges && MarkdownInlineCodeEdit.reachesEdge(selection, of: $0))
        }
    }

    func allowsInlineProseFormatting(in selection: NSRange) -> Bool {
        MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: inlineCodeSpans(touching: selection))
    }

    func handleInlineCodeFormatting(_ style: MarkdownInlineStyle, in selection: NSRange) -> Bool {
        let code = inlineCodeSpans(touching: selection)
        if style == .code, let span = code.first,
           MarkdownInlineCodeEdit.contains(selection, in: span.contentRange) || selection == span.sourceRange {
            let edit = MarkdownInlineCodeEdit.unwrap(span, in: textView.string as NSString, selection: selection)
            applyStructuredReplacements(
                [(edit.replacementRange, edit.replacementString)],
                selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
                actionName: style.actionName
            )
            return true
        }
        guard MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: code) else { return true }
        if style == .code, selection.length > 0,
           !code.isEmpty || !inlineCodeSpans(touching: selection, includingEdges: true).isEmpty {
            if let text = textView.plainCopyText(for: [selection]),
               let edit = MarkdownInlineCodeEdit.wrap(text, replacing: selection, in: textView.string as NSString) {
                applyStructuredReplacements(
                    [(edit.replacementRange, edit.replacementString)],
                    selectedRangeAfterEdit: edit.selectedRangeAfterEdit,
                    actionName: style.actionName
                )
            }
            return true
        }
        return false
    }

    func inlineCodePastePlan(
        in source: NSString, for replacements: [MarkdownInlineCodeEdit.Replacement]
    ) -> MarkdownInlineCodeEdit.Plan? {
        guard !sourceCodeMode, let first = replacements.first, let last = replacements.last else {
            return MarkdownInlineCodeEdit.Plan(contents: replacements)
        }
        let envelope = NSUnionRange(first.range, last.range)
        return MarkdownInlineCodeEdit.plan(
            in: source, spans: inlineCodeSpans(touching: envelope, includingEdges: true),
            replacements: replacements, syntaxOptions: syntaxOptions
        )
    }

    /// Backticks typed inside a rendered code span are literal, except
    /// when stepping over an existing closer with automatic pairing on.
    func insertBacktickPreservingInlineCode(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, textView.isEditable, !isApplyingStructuredEdit else { return false }
        let source = textView.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return false }
        guard let span = inlineCodeSpans(touching: selection).first(where: {
            MarkdownInlineCodeEdit.contains(selection, in: $0.contentRange)
        }) else { return false }
        // Typing an existing closer is still the usual way out of an
        // automatically paired code span. Everywhere else in the body a
        // typed backtick is a single literal character.
        if selection.length == 0, selection.location == span.closingMarkupRange.location,
           source.character(at: selection.location) == 0x60, EditorPreferences.autoPairDelimiters() {
            return false
        }
        return applyInlineCodeEdit(in: selection, replacement: "`", spans: [span], source: source, force: true)
    }

    func repairInlineCodeTextChange(in range: NSRange, replacement: String) -> Bool {
        guard !sourceCodeMode, !textView.hasMarkedText(), textView.formattedComposition == nil else { return false }
        let source = textView.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(range, in: source),
              !replacement.contains(where: \.isNewline) else { return false }
        let end = NSMaxRange(range)
        let sensitiveEdge = [range.location - 1, range.location, end - 1, end].contains {
            (0..<source.length).contains($0) && [0x60, 0x20].contains(source.character(at: $0))
        }
        guard sensitiveEdge || replacement.contains("`") else { return false }
        let spans = inlineCodeSpans(touching: range, includingEdges: true)
        guard !spans.isEmpty else { return false }
        return applyInlineCodeEdit(in: range, replacement: replacement, spans: spans, source: source)
    }

    private func applyInlineCodeEdit(
        in range: NSRange, replacement: String, spans: [MarkdownSpan], source: NSString, force: Bool = false
    ) -> Bool {
        let edits = [(range: range, replacement: replacement)]
        guard let plan = MarkdownInlineCodeEdit.plan(
                  in: source,
                  spans: spans,
                  replacements: edits,
                  syntaxOptions: syntaxOptions
              ),
              let content = plan.contents.first else { return true }
        guard force || !plan.boundaries.isEmpty || content.replacement != replacement else { return false }
        let offset = boundaryDelta(before: range.location, for: plan.boundaries)
        let selection = NSRange(location: range.location + content.replacement.utf16.count + offset, length: 0)
        applyStructuredReplacements(plan.contents + plan.boundaries, selectedRangeAfterEdit: selection)
        return true
    }

    func boundaryDelta(before location: Int, for boundaries: [(range: NSRange, replacement: String)]) -> Int {
        boundaries.filter { NSMaxRange($0.range) <= location }
            .reduce(0) { $0 + $1.replacement.utf16.count - $1.range.length }
    }
}

extension MarkdownTextView {
    func handleLiteralBacktick(_ input: Any, replacing replacementRange: NSRange) -> Bool {
        guard input as? String == "`", !isPerformingPaste else { return false }
        let selection = replacementRange.location == NSNotFound ? selectedRange() : replacementRange
        return markdownContainer?.insertBacktickPreservingInlineCode(in: selection) == true
    }
}

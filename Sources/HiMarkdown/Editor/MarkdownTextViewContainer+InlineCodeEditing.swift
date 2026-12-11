import AppKit

extension MarkdownTextViewContainer {
    func inlineCodeSpans(touching selection: NSRange) -> [MarkdownSpan] {
        guard !sourceCodeMode else { return [] }
        let spans: [MarkdownSpan]
        if let document = lastRenderedDocument, lastRenderedTextVersion == textVersion,
           lastRenderedSnapshot?.syntaxOptions == syntaxOptions {
            let ordered = lastRenderedSourceOrderedSpans ?? document.spans
            let indices = lastRenderedSpanIndex?.candidateIndices(touching: selection) ?? ordered.indices
            spans = Array(ordered[indices])
        } else {
            let source = textView.string
            guard (source as NSString).range(of: "`").location != NSNotFound else { return [] }
            spans = renderer.parse(source).spans
        }
        return spans.filter { $0.kind == .code && MarkdownInlineCodeEdit.touches(selection, span: $0) }
    }

    func allowsInlineProseFormatting(in selection: NSRange) -> Bool {
        MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: inlineCodeSpans(touching: selection))
    }

    func handleInlineCodeFormatting(_ style: MarkdownInlineStyle, in selection: NSRange) -> Bool {
        let code = inlineCodeSpans(touching: selection)
        if style == .code, let span = code.first,
           MarkdownInlineCodeEdit.contains(selection, in: span.contentRange) || selection == span.sourceRange {
            let edit = MarkdownInlineCodeEdit.unwrap(span, in: textView.string as NSString, selection: selection)
            applyStructuredReplacements([(edit.replacementRange, edit.replacementString)],
                                        selectedRangeAfterEdit: edit.selectedRangeAfterEdit, actionName: style.actionName)
            return true
        }
        return !MarkdownInlineCodeEdit.allowsProseFormatting(selection, across: code)
    }

    func inlineCodeBoundaryReplacements(
        in source: NSString, for replacements: [(range: NSRange, replacement: String)]
    ) -> [(range: NSRange, replacement: String)] {
        guard !sourceCodeMode, let first = replacements.first, let last = replacements.last else { return [] }
        let envelope = NSUnionRange(first.range, last.range)
        return MarkdownInlineCodeEdit.boundaryReplacements(
            in: source, spans: inlineCodeSpans(touching: envelope), replacements: replacements, syntaxOptions: syntaxOptions
        )
    }

    /// Backticks typed inside a rendered code span are literal, except
    /// when stepping over an existing closer with automatic pairing on.
    func insertBacktickPreservingInlineCode(in selection: NSRange) -> Bool {
        guard !sourceCodeMode, textView.isEditable, !isApplyingStructuredEdit else { return false }
        let source = textView.string as NSString
        guard MarkdownSelectionRangeValidator.isValid(selection, in: source) else { return false }
        if lastRenderedTextVersion != textVersion {
            let touchesRenderedCode = [selection.location - 1, selection.location].contains { location in
                (0..<sourceTextStorage.length).contains(location)
                    && sourceTextStorage.attribute(.hiMarkdownInlineCode, at: location, effectiveRange: nil) != nil
            }
            guard touchesRenderedCode else { return false }
        }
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
        let edits = [(range: selection, replacement: "`")]
        let boundaries = MarkdownInlineCodeEdit.boundaryReplacements(
            in: source, spans: [span], replacements: edits, syntaxOptions: syntaxOptions
        )
        let offset = boundaryDelta(before: selection.location, for: boundaries)
        applyStructuredReplacements(edits + boundaries,
                                    selectedRangeAfterEdit: NSRange(location: selection.location + 1 + offset, length: 0))
        return true
    }

    func boundaryDelta(before location: Int, for boundaries: [(range: NSRange, replacement: String)]) -> Int {
        boundaries.filter { NSMaxRange($0.range) <= location }
            .reduce(0) { $0 + $1.replacement.utf16.count - $1.range.length }
    }
}

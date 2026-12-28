import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

extension MarkdownEditorController {
    /// Toggles an inline style (bold/italic/code/strikethrough) over the
    /// selection, applying the EditorKit edit and re-rendering.
    func toggleInlineStyle(_ style: MarkdownInlineStyle) {
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard allowsFormat(MarkdownFormatCommand(style)) else { return }
        // A selection spanning lines wraps per line (markers stay outside
        // the delimiters; blank lines skip), matching macOS.
        let source = textView.textStorage.string
        // Inside math, bold/italic/strikethrough use LaTeX macros (\mathbf /
        // \mathit / \cancel) rather than Markdown `**`/`*`/`~~`, which are not
        // valid there. Mirrors the macOS in-math formatting branch; styles with
        // no math equivalent (code, highlight, inline math) return nil and fall
        // through to the normal handling below.
        if typingRegion(at: textView.selectedRange.location) == .math,
           let mathEdit = MarkdownMathInlineFormatEdit.edit(
               text: source, selectedRange: textView.selectedRange, style: style
           ) {
            apply(mathEdit)
            return
        }
        if handleInlineCodeFormatting(style, in: textView.selectedRange) || holdInlineFormat(style) { return }
        if let multiLine = MarkdownInlineEditor.multiLineWrapReplacements(
            text: source, selectedRange: textView.selectedRange, style: style
        ) {
            applyInlineReplacements(multiLine.replacements, selectedAfter: multiLine.selectedRangeAfterEdit)
            return
        }
        applyInlineEdit { source, range in
            MarkdownInlineEditor.edit(text: source, selectedRange: range, style: style)
        }
    }

    /// Markdown has no mark of its own for underlined words, so they get the `<u>` tag.
    func toggleUnderline() {
        if textView.markedTextRange != nil { textView.unmarkText() }
        let selection = textView.selectedRange
        guard allowsFormat(.underline), MarkdownInlineCodeEdit.allowsProseFormatting(
            selection, across: parseCache.current().document.spans
        ) else { return }
        let inMath = typingRegion(at: selection.location) == .math
        applyInlineEdit { source, range in
            (inMath ? MarkdownMathInlineFormatEdit.underlineEdit(text: source, selectedRange: range) : nil)
                ?? MarkdownUnderlineEditor.edit(text: source, selectedRange: range)
        }
    }

    func setHeadingLevel(_ level: Int) {
        guard allowsFormat(.heading) else { return }
        // Taking an item out of a numbered list splits the list.
        applyRenumberedBlockEdit { source, range in
            MarkdownBlockEditor.headingEdit(text: source, selectedRange: range, level: level)
        }
    }

    /// Takes every line style off: a heading, a list marker, a quote or the fences of code.
    func makeBodyText() {
        guard !toggleCodeBlockStyle(onlyRemoving: true), allowsFormat(.heading) else { return }
        setHeadingLevel(0)
        let source = textView.textStorage.string as NSString
        if MarkdownBlockEditor.lineType(at: textView.selectedRange.location, in: source).isQuoted { toggleBlockquote() }
    }

    /// Returns whether the document changed.
    @discardableResult
    func toggleCodeBlockStyle(onlyRemoving: Bool = false) -> Bool {
        let blocks = parseCache.current().sourceOrderedBlocks
        let source = textView.textStorage.string
        let selection = textView.selectedRange
        guard MarkdownBlockEditor.fencedBlock(enclosing: selection, blocks: blocks, in: source as NSString) != nil
            || !onlyRemoving && allowsFormat(.codeBlock),
            let edit = MarkdownBlockEditor.codeStyleEdit(
                text: source, selectedRange: selection, sourceOrderedBlocks: blocks
            ) else { return false }
        apply(edit)
        return true
    }

    func toggleBulletList() {
        guard allowsFormat(.list) else { return }
        applyRenumberedBlockEdit { MarkdownBlockEditor.unorderedListEdit(text: $0, selectedRange: $1) }
    }

    func toggleNumberedList() {
        guard allowsFormat(.list) else { return }
        applyRenumberedBlockEdit { MarkdownBlockEditor.orderedListEdit(text: $0, selectedRange: $1) }
    }

    func toggleTaskList() {
        guard allowsFormat(.list) else { return }
        applyBlockEdit { MarkdownBlockEditor.taskListEdit(text: $0, selectedRange: $1) }
    }

    func toggleBlockquote() {
        guard allowsFormat(.quote) else { return }
        applyBlockEdit { MarkdownBlockEditor.blockquoteEdit(text: $0, selectedRange: $1) }
    }

    /// Moves selected list items one level using the same structure as the Mac editor.
    func indentSelection(_ direction: MarkdownBlockIndentationDirection) {
        guard typingRegion(at: textView.selectedRange.location) != .codeBlock else { return }
        applyRenumberedBlockEdit {
            MarkdownBlockEditor.indentationEdit(text: $0, selectedRange: $1, direction: direction)
        }
    }

    /// Wraps the selection (or inserts an empty scaffold) in a fenced code block.
    func insertCodeBlock() {
        guard allowsFormat(.codeBlock) else { return }
        applyBlockEdit { MarkdownBlockEditor.fencedCodeEdit(text: $0, selectedRange: $1) }
    }

    /// Wraps the selection (or inserts an empty scaffold) in a `$$` display-math block.
    func insertMathBlock() {
        guard allowsFormat(.mathBlock) else { return }
        applyBlockEdit { MarkdownBlockEditor.mathBlockEdit(text: $0, selectedRange: $1) }
    }

    /// A formula within the line, or a block of its own where there is no text on the line.
    func insertMath() {
        let source = textView.textStorage.string as NSString
        let line = source.substring(with: source.lineRange(for: textView.selectedRange))
        if textView.selectedRange.length == 0, line.allSatisfy(\.isWhitespace) {
            insertMathBlock()
        } else {
            toggleInlineStyle(.inlineMath)
        }
    }

    /// Adds the reference at the caret and goes on with the note at the end of the document.
    func insertFootnote() {
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard allowsFormat(.footnote), let edit = MarkdownFootnoteEdit.edit(
            text: textView.textStorage.string, selectedRange: textView.selectedRange
        ) else { return }
        applyInlineReplacements(edit.replacements, selectedAfter: edit.selectedRangeAfterEdit)
        textView.scrollRangeToVisible(textView.selectedRange)
    }

    func toggleCallout(_ kind: MarkdownBlock.AlertKind) {
        guard allowsFormat(.quote) else { return }
        applyBlockEdit { MarkdownBlockEditor.alertEdit(kind: kind, text: $0, selectedRange: $1) }
    }

    /// Strips inline markup (bold, italic, code, links, …) from the selection,
    /// the keyboard counterpart (command-\) of the Mac editor's Clear Formatting.
    func clearFormatting() {
        applyBlockEdit {
            MarkdownClearFormatter.edit(text: $0, selectedRange: $1, document: self.parsedDocument(for: $0))
        }
    }

    /// Toggles the checkbox of the task-list item on the caret's line — the
    /// keyboard (Cmd+Shift+U) and VoiceOver counterpart of tapping the rendered
    /// checkbox glyph. No-op (returns false) when the caret isn't on a task line.
    @discardableResult
    func toggleTaskCheckboxAtCaret() -> Bool {
        let source = textView.textStorage.string
        let selection = textView.selectedRange
        guard let edit = MarkdownBlockEditor.taskListCompletionEditOnLine(
                  text: source,
                  characterLocation: selection.location
              ),
              !MarkdownBlockEditor.taskMarkerIsLiteral(edit.replacementRange, in: parsedDocument(for: source))
        else { return false }
        apply(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString,
            selectedAfter: selection
        )
        return true
    }

    /// Inserts a thematic break (`---`) as its own block.
    func insertThematicBreak() {
        guard allowsFormat(.thematicBreak) else { return }
        applyBlockEdit { MarkdownBlockEditor.thematicBreakEdit(text: $0, selectedRange: $1) }
    }

    /// Wraps the selection in an HTML comment (`<!-- … -->`), or toggles an
    /// existing one off — the keyboard counterpart of the Mac editor's command.
    func toggleComment() {
        guard allowsFormat(.comment) else { return }
        applyInlineEdit { MarkdownInlineEditor.htmlCommentEdit(text: $0, selectedRange: $1) }
    }

    func applyInlineEdit(_ make: (String, NSRange) -> MarkdownInlineEdit?) {
        let source = textView.textStorage.string
        guard let edit = make(source, textView.selectedRange) else { return }
        apply(edit)
    }

    private func applyBlockEdit(_ make: (String, NSRange) -> MarkdownBlockEdit?) {
        let source = textView.textStorage.string
        guard let edit = make(source, textView.selectedRange) else { return }
        apply(edit)
    }

    private func applyRenumberedBlockEdit(_ make: (String, NSRange) -> MarkdownBlockEdit?) {
        let source = textView.textStorage.string
        // List/task toggles must not rewrite leading front matter (verbatim
        // metadata), matching the macOS list-command gates.
        guard !locationIsInLeadingFrontMatter(textView.selectedRange.location, in: source) else { return }
        guard let edit = make(source, textView.selectedRange) else { return }
        applyRenumbering(edit)
    }

    // MARK: - Checkbox taps

    /// Toggles a task checkbox when `location` falls on its glyph's marker
    /// range; returns false when the tap is ordinary text.
    func toggleCheckbox(atCharacterIndex location: Int) -> Bool {
        let storage = textView.textStorage
        guard location >= 0, location < storage.length,
              storage.attribute(.hiMarkdownCheckboxGlyph, at: location, effectiveRange: nil) != nil,
              let edit = MarkdownBlockEditor.taskListCompletionEdit(
                  text: storage.string, characterLocation: location
              ) else {
            return false
        }
        apply(edit)
        Haptics.created()
        return true
    }
}

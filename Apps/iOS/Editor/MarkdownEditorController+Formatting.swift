import EditorKit
import MarkdownCore
import MarkdownRender
import UIKit

extension MarkdownEditorController {
    /// The block-format keys active for the line the caret sits on, so the
    /// toolbar can highlight the current heading/list/quote. Detection is by the
    /// line's leading marker (reliable and nesting-free); inline styles are not
    /// reflected.
    func activeBlockKeys() -> Set<String> {
        let ns = textView.textStorage.string as NSString
        guard ns.length > 0 else { return [] }
        let lineRange = ns.lineRange(for: NSRange(location: min(textView.selectedRange.location, ns.length), length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }

        var keys: Set<String> = []
        if MarkdownBlockMarkerParser.headingLevel(in: line) > 0 { keys.insert("heading") }
        if MarkdownBlockMarkerParser.blockquoteMarker(in: line) != nil { keys.insert("quote") }
        if MarkdownBlockMarkerParser.taskListMarker(in: line) != nil {
            keys.insert("task")
        } else if MarkdownBlockMarkerParser.unorderedListMarker(in: line) != nil {
            keys.insert("bullet")
        } else if MarkdownBlockMarkerParser.orderedListMarker(in: line) != nil {
            keys.insert("numbered")
        }
        return keys
    }

    /// The inline-style keys (bold/italic/code/strike) whose span contains the
    /// caret, consulting both the top-level spans and the nested-emphasis
    /// recovery so a caret inside `**bold _and italic_**` marks both.
    func activeInlineKeys() -> Set<String> {
        let length = textView.textStorage.length
        let caret = min(textView.selectedRange.location, length)
        let parsed = parseCache.current()
        var keys: Set<String> = []
        for style in pendingInlineFormat?.format.styles ?? [] {
            switch style {
            case .strong: keys.insert("bold")
            case .emphasis: keys.insert("italic")
            case .code: keys.insert("code")
            case .strikethrough: keys.insert("strike")
            case .highlight, .inlineMath: break
            }
        }
        for spans in [parsed.document.spans, parsed.nestedEmphasis] {
            for span in spans where NSLocationInRange(caret, span.sourceRange) {
                switch span.kind {
                case .strong: keys.insert("bold")
                case .emphasis: keys.insert("italic")
                case .strongEmphasis: keys.formUnion(["bold", "italic"])
                case .code: keys.insert("code")
                case .strikethrough: keys.insert("strike")
                default: break
                }
            }
        }
        return keys
    }

    /// Buttons whose command would only add stray symbols where the caret is.
    func unavailableFormatKeys() -> Set<String> {
        let commands: [(String, MarkdownFormatCommand)] = [
            ("heading", .heading), ("bold", .bold), ("italic", .italic), ("code", .inlineCode),
            ("strike", .strikethrough), ("bullet", .list), ("numbered", .list), ("task", .list),
            ("quote", .quote), ("codeblock", .codeBlock), ("mathblock", .mathBlock), ("link", .link),
            ("image", .image)
        ]
        guard let availability = formatAvailability else { return [] }
        return Set(commands.filter { !availability.allows($0.1) }.map(\.0))
    }

    /// Block- and inline-format keys for the line and span the caret sits in.
    func activeFormatKeys() -> Set<String> {
        activeBlockKeys().union(activeInlineKeys())
    }

    // MARK: - Formatting commands (keyboard toolbar)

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

    func wrapInLink() {
        if textView.markedTextRange != nil { textView.unmarkText() }
        guard allowsFormat(.link), allowsLinkCommand() else { return }
        // With a non-empty selection and a URL on the clipboard, wrap the
        // selection straight into a link to that URL (`[selection](url)`) instead
        // of an empty destination — the same convenience as the macOS Link
        // command. Otherwise fall back to the empty-destination scaffold.
        if textView.selectedRange.length > 0, let url = Self.supportedClipboardURLString() {
            applyInlineEdit { source, range in
                MarkdownInlineEditor.linkEdit(text: source, selectedRange: range, destination: url)
            }
            return
        }
        applyInlineEdit { source, range in
            MarkdownInlineEditor.linkEdit(text: source, selectedRange: range)
        }
    }

    /// The clipboard's plain-text payload when it is a supported absolute URL
    /// (http/https/mailto/file), for the Link command's auto-destination.
    /// Mirrors the macOS `supportedPastedURLString` scheme allow-list.
    private static func supportedClipboardURLString() -> String? {
        guard UIPasteboard.general.hasStrings,
              let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: pasted),
              let scheme = url.scheme?.lowercased(),
              ["http", "https", "mailto", "file"].contains(scheme) else {
            return nil
        }
        return pasted
    }

    func setHeadingLevel(_ level: Int) {
        guard allowsFormat(.heading) else { return }
        applyBlockEdit { source, range in
            MarkdownBlockEditor.headingEdit(text: source, selectedRange: range, level: level)
        }
    }

    /// Cycles the caret line's heading through paragraph -> H1 -> H2 -> H3 ->
    /// paragraph, so the single toolbar control reaches every common level
    /// (deeper headings can still be typed directly).
    func cycleHeading() {
        let next = currentHeadingLevel >= 3 ? 0 : currentHeadingLevel + 1
        setHeadingLevel(next)
    }

    /// The ATX heading level (0 for none) of the line the caret sits on.
    var currentHeadingLevel: Int {
        let ns = textView.textStorage.string as NSString
        let lineRange = ns.lineRange(for: NSRange(location: textView.selectedRange.location, length: 0))
        var line = ns.substring(with: lineRange)
        if line.hasSuffix("\n") { line.removeLast() }
        return MarkdownBlockMarkerParser.headingLevel(in: line)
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

    private func applyInlineEdit(_ make: (String, NSRange) -> MarkdownInlineEdit?) {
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

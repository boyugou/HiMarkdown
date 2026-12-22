import Foundation

/// Formatting chosen before any text exists. Writing an empty pair into the
/// document is unsafe: `****` parses as a divider and `~~~~` opens a code
/// fence over everything below. The styles wait here until there is a
/// character to enclose, so choosing Bold and moving away changes nothing.
///
/// Text enters the document natively first and is enclosed once it settles.
/// An input method can then compose over several keystrokes without its marked
/// text ever being replaced.
public struct MarkdownPendingInlineFormat: Equatable {
    public private(set) var styles: [MarkdownInlineStyle]
    public private(set) var caret: Int

    public init?(style: MarkdownInlineStyle, text: String, selection: NSRange) {
        guard selection.length == 0,
              let edit = MarkdownInlineEditor.edit(text: text, selectedRange: selection, style: style),
              // Any other result removes existing formatting around the caret.
              edit.replacementRange == selection, edit.replacementString == style.delimiter + style.delimiter
        else { return nil }
        styles = [style]
        caret = selection.location
    }

    /// The styles, the outermost first, of text that was deleted at `caret`.
    init?(styles: [MarkdownInlineStyle], caret: Int) {
        guard !styles.isEmpty else { return nil }
        self.styles = styles
        self.caret = caret
    }

    /// The same command again takes the style back. Nil means none remain.
    public func toggling(_ style: MarkdownInlineStyle) -> Self? {
        var copy = self
        if let index = copy.styles.firstIndex(of: style) {
            copy.styles.remove(at: index)
        } else {
            copy.styles.append(style)
        }
        return copy.styles.isEmpty ? nil : copy
    }

    public enum Outcome: Equatable {
        /// Encloses the typed text and leaves the caret before the closing delimiters.
        case enclose(MarkdownInlineEdit)
        /// Only spaces so far. Emphasis cannot open before a space, so wait.
        case wait(MarkdownPendingInlineFormat)
        case discard
    }

    /// `typed` is the text now in the document immediately after `caret`.
    public func resolve(typed: String) -> Outcome {
        let isSpace: (Character) -> Bool = { $0 == " " || $0 == "\t" }
        guard !typed.isEmpty, !typed.contains(where: \.isNewline) else { return .discard }
        guard !typed.allSatisfy(isSpace) else {
            var moved = self
            moved.caret += typed.utf16.count
            return .wait(moved)
        }
        let lead = String(typed.prefix(while: isSpace))
        let trail = String(typed.reversed().prefix(while: isSpace).reversed())
        let body = String(typed.dropFirst(lead.count).dropLast(trail.count))
        // Someone typing the delimiters is formatting by hand.
        guard !body.allSatisfy({ "*_~`=$".contains($0) }) else { return .discard }
        // Code is literal, so it has to be the innermost pair.
        let ordered = styles.filter { !$0.isLiteral } + styles.filter(\.isLiteral)
        let opening = ordered.map(\.delimiter).joined()
        let closing = ordered.reversed().map(\.delimiter).joined()
        let replacement = lead + opening + body + closing + trail
        let caretOffset = trail.isEmpty ? replacement.utf16.count - closing.utf16.count : replacement.utf16.count
        return .enclose(MarkdownInlineEdit(
            replacementRange: NSRange(location: caret, length: typed.utf16.count),
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: caret + caretOffset, length: 0)
        ))
    }
}

private extension MarkdownInlineStyle {
    var isLiteral: Bool { self == .code || self == .inlineMath }
}

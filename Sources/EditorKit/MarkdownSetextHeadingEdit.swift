import Foundation
import MarkdownCore

/// A Setext title and its underline are one editable row, even though the
/// paragraph below starts two or three line breaks after the title text.
public enum MarkdownSetextHeadingEdit {
    public static func returnEdit(
        in source: String, heading: MarkdownBlock, selection: NSRange,
        inlineBreak: (NSRange, String?) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        let text = source as NSString
        guard let underline = heading.setextUnderlineRange, underline.location > 0,
              NSMaxRange(heading.sourceRange) <= text.length, selection.location >= heading.sourceRange.location,
              selection.location < underline.location else { return nil }
        let precedingLine = text.lineRange(for: NSRange(location: underline.location - 1, length: 0))
        let titleEnd = NSMaxRange(MarkdownBlockEditor.lineContentRange(in: text, lineRange: precedingLine))
        guard NSMaxRange(selection) <= titleEnd else { return nil }
        if selection.length == 0, selection.location >= NSMaxRange(heading.contentRange) {
            return paragraphBreakAfterSetextHeading(heading, in: source)
        }
        // A soft break at either end of the cut already separates the two
        // pieces. Leaving it in place detaches the rule or adds an empty row.
        var cut = selection
        let line = text.lineRange(for: NSRange(location: cut.location, length: 0))
        if cut.location == line.location, cut.location > heading.sourceRange.location {
            let previous = text.lineRange(for: NSRange(location: cut.location - 1, length: 0))
            let end = NSMaxRange(MarkdownBlockEditor.lineContentRange(in: text, lineRange: previous))
            cut = NSRange(location: end, length: NSMaxRange(cut) - end)
        }
        let last = text.lineRange(for: NSRange(location: NSMaxRange(cut), length: 0))
        if NSMaxRange(last) < underline.location,
           NSMaxRange(cut) == NSMaxRange(MarkdownBlockEditor.lineContentRange(in: text, lineRange: last)) {
            cut.length = NSMaxRange(last) - cut.location
        }
        return splitSetextHeading(heading, selection: cut, titleEnd: titleEnd, in: text, inlineBreak: inlineBreak)
    }

    private static func splitSetextHeading(
        _ heading: MarkdownBlock, selection: NSRange, titleEnd: Int, in source: NSString,
        inlineBreak: (NSRange, String?) -> MarkdownBlockEdit?
    ) -> MarkdownBlockEdit? {
        let start = heading.sourceRange.location
        let end = NSMaxRange(heading.sourceRange)
        let left = NSRange(location: start, length: selection.location - start)
        let right = NSRange(location: NSMaxRange(selection), length: titleEnd - NSMaxRange(selection))
        let visible = CharacterSet.whitespacesAndNewlines.inverted
        if source.rangeOfCharacter(from: visible, range: left).location == NSNotFound {
            // A break before all remaining title text keeps that title intact.
            if source.rangeOfCharacter(from: visible, range: right).location != NSNotFound {
                return inlineBreak(selection, nil)
                    ?? MarkdownBlockEditor.paragraphBreakReturnEdit(text: source as String, selectedRange: selection)
            }
            // Replacing the entire title also removes its now meaningless rule.
            return MarkdownBlockEdit(
                replacementRange: heading.sourceRange,
                replacementString: "",
                selectedRangeAfterEdit: NSRange(location: start, length: 0)
            )
        }
        guard let continuation = paragraphBreakAfterSetextHeading(heading, in: source as String) else { return nil }
        let authoredRule = source.substring(with: NSRange(location: titleEnd, length: end - titleEnd))
        let breakLength = continuation.selectedRangeAfterEdit.location - end
        let bodyBreak = (continuation.replacementString as NSString).substring(to: breakLength)
        let separator = authoredRule + bodyBreak
        let split = inlineBreak(selection, separator)
        let plain = MarkdownBlockEditor.paragraphBreakReturnEdit(text: source as String, selectedRange: selection)
        guard let cut = split?.replacementRange ?? plain?.replacementRange,
              NSMaxRange(cut) <= titleEnd else { return nil }
        let pendingBody = source.substring(with: NSRange(location: NSMaxRange(cut), length: titleEnd - NSMaxRange(cut)))
        // Retain a separator after the new paragraph when another block had
        // immediately followed the original underline.
        let trailingBreak = (continuation.replacementString as NSString).substring(from: breakLength)
        return MarkdownBlockEdit(
            replacementRange: NSRange(location: cut.location, length: end - cut.location),
            replacementString: (split?.replacementString ?? separator) + pendingBody + trailingBreak,
            selectedRangeAfterEdit: split?.selectedRangeAfterEdit ?? NSRange(
                location: cut.location + separator.utf16.count,
                length: 0
            )
        )
    }

    private static func paragraphBreakAfterSetextHeading(
        _ heading: MarkdownBlock,
        in text: String
    ) -> MarkdownBlockEdit? {
        let end = NSMaxRange(heading.sourceRange)
        guard let edit = MarkdownBlockEditor.paragraphBreakReturnEdit(
            text: text, selectedRange: NSRange(location: end, length: 0)
        ) else { return nil }

        let source = text as NSString
        let nextLine = NSMaxRange(source.lineRange(for: NSRange(location: end, length: 0)))
        guard nextLine < source.length else { return edit }
        let following = source.lineRange(for: NSRange(location: nextLine, length: 0))
        let content = MarkdownBlockEditor.lineContentRange(in: source, lineRange: following)
        guard !source.substring(with: content).trimmingCharacters(in: .whitespaces).isEmpty else { return edit }

        // Preserve a following block even when there was only one line break
        // after the underline. Otherwise new prose can join the next title.
        let separator = source.substring(with: NSRange(location: end, length: nextLine - end))
        return MarkdownBlockEdit(
            replacementRange: edit.replacementRange,
            replacementString: edit.replacementString + separator,
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit
        )
    }

    public enum BoundaryAction {
        case join(MarkdownBlockEdit)
        case move(Int)
    }

    /// Backspace and forward Delete act on the same visible line break. Keep
    /// the authored underline on its own line. Stop at structured content.
    public static func deletingBoundary(
        at caret: Int, forward: Bool, in source: String, parse: @autoclosure () -> MarkdownParsePrior,
        syntaxOptions: MarkdownSyntaxOptions = .default
    ) -> BoundaryAction? {
        let text = source as NSString
        guard let rule = neighboringRule(at: caret, forward: forward, in: text) else { return nil }
        let prior = parse()
        let parsed = prior.document
        guard let heading = parsed.blocks.first(where: { $0.setextUnderlineRange?.location == rule.location })
        else { return nil }
        let titleEnd = NSMaxRange(heading.contentRange)
        let ruleEnd = NSMaxRange(heading.sourceRange)
        let after = NSMaxRange(rule)
        guard after > ruleEnd else { return caret == titleEnd ? .move(caret) : nil }
        var next = text.lineRange(for: NSRange(location: after, length: 0))
        if next.length > 0, isBlank(next, in: text) {
            next = text.lineRange(for: NSRange(location: NSMaxRange(next), length: 0))
        }
        let atBreak = caret == (forward ? titleEnd : next.location)
        let fallback: BoundaryAction? = atBreak ? .move(forward ? next.location : titleEnd) : nil
        let body = MarkdownBlockEditor.lineContentRange(in: text, lineRange: next)
        guard body.length > 0, parsed.blocks.contains(where: {
            $0.kind == .paragraph && $0.sourceRange.location == body.location && $0.literalRanges.isEmpty
        }) else { return fallback }

        // Moving only the first line must not split a link or other span
        // across the rule, or pull a standalone image into the title.
        let end = NSMaxRange(body)
        if prior.nestedEmphasis.contains(where: {
            $0.sourceRange.location < end && NSMaxRange($0.sourceRange) > end
        }) { return fallback }
        var edges: [MarkdownSpan] = []
        for span in parsed.spans {
            let range = span.sourceRange
            if range.location < end, NSMaxRange(range) > end { return fallback }
            if case .image = span.kind, NSIntersectionRange(range, body).length > 0 { return fallback }
            if NSMaxRange(range) == titleEnd || range.location == body.location { edges.append(span) }
        }

        let bounds = NSRange(location: titleEnd, length: body.location - titleEnd)
        let cut = MarkdownInlineBoundaries.joinedBoundary(
            bounds, between: edges, in: parsed, syntaxOptions: syntaxOptions
        )
        guard atBreak || caret == (forward ? cut.location : NSMaxRange(cut)) else { return nil }
        let underline = NSRange(location: titleEnd, length: ruleEnd - titleEnd)
        let continuation = NSRange(location: NSMaxRange(cut), length: end - NSMaxRange(cut))
        return .join(MarkdownBlockEdit(
            replacementRange: NSRange(location: cut.location, length: end - cut.location),
            replacementString: text.substring(with: continuation) + text.substring(with: underline),
            selectedRangeAfterEdit: NSRange(location: cut.location, length: 0)
        ))
    }

    /// Keep ordinary deletions off the path that bridges the full source.
    package static func mayCrossBoundary(_ character: unichar) -> Bool {
        switch character {
        case 10, 13, 42, 95, 126, 61, 94, 91, 93, 60, 62: true // line breaks and *_~=^[]<>
        default: false
        }
    }

    /// An insertion point can be just inside a reopened inline style. Defer
    /// reading the parse until a nearby line can actually be an underline.
    private static func neighboringRule(at caret: Int, forward: Bool, in text: NSString) -> NSRange? {
        let offset = forward ? caret : caret - 1
        guard offset >= 0, offset < text.length else { return nil }
        let character = text.character(at: offset)
        let newline = character == 10 || character == 13
        guard mayCrossBoundary(character) else { return nil }
        var line = text.lineRange(for: NSRange(location: offset, length: 0))
        if forward {
            guard NSMaxRange(line) < text.length else { return nil }
            line = text.lineRange(for: NSRange(location: NSMaxRange(line), length: 0))
        } else {
            if !newline {
                guard line.location > 0 else { return nil }
                line = text.lineRange(for: NSRange(location: line.location - 1, length: 0))
            }
            if isBlank(line, in: text), line.location > 0 {
                line = text.lineRange(for: NSRange(location: line.location - 1, length: 0))
            }
        }
        let contents = MarkdownBlockEditor.lineContentRange(in: text, lineRange: line)
        return MarkdownParser().setextUnderlineLevel(in: text.substring(with: contents)) == nil ? nil : line
    }

    private static func isBlank(_ line: NSRange, in text: NSString) -> Bool {
        text.rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, range: line).location == NSNotFound
    }
}

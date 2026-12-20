import Foundation
import MarkdownCore

extension MarkdownClipboardProjection {
    func inlineText(_ text: String, selection: NSRange) -> String {
        let source = text as NSString
        var changes = ClipboardTextChanges()
        appendInlineContent(
            in: source,
            range: NSRange(location: 0, length: source.length),
            offset: 0,
            selection: selection,
            depth: 0,
            tableCell: true,
            changes: &changes
        )
        return changes.text(in: selection, source: source)
    }

    func appendInline(
        _ span: MarkdownSpan,
        in text: NSString,
        offset: Int,
        selection: NSRange,
        depth: Int = 0,
        tableCell: Bool = false,
        changes: inout ClipboardTextChanges
    ) {
        let range = NSRange(location: offset + span.sourceRange.location, length: span.sourceRange.length)
        let content = NSRange(location: offset + span.contentRange.location, length: span.contentRange.length)
        guard NSIntersectionRange(range, selection).length > 0 else { return }
        switch span.kind {
        case .hashtag: break
        case .emoji(let name):
            if let emoji = EmojiShortcodes.emoji(for: name.lowercased()) { changes.replace(range, with: emoji) }
        case .footnoteReference:
            changes.remove(range)
        case .hardLineBreak:
            if text.character(at: span.openingMarkupRange.location) == 0x3C {
                changes.replace(range, with: "\n")
            } else {
                changes.remove(range)
            }
        case .escape where tableCell && text.character(at: span.contentRange.location) == 0x7C:
            // Table-level decoding already consumed the pipe escape. A remaining
            // backslash before that pipe belongs to the cell's actual text.
            break
        case .code, .inlineMath, .escape, .wikilink, .ruby:
            changes.retainContent(of: range, content: content)
        default:
            changes.retainContent(of: range, content: content)
            // The primary parser can return just the outer link/emphasis span.
            // Reuse its inline grammar for the label, leaving code spans opaque.
            if depth < 32, content.length < range.length, NSIntersectionRange(content, selection).length > 0 {
                appendInlineContent(
                    in: text,
                    range: span.contentRange,
                    offset: offset,
                    selection: selection,
                    depth: depth + 1,
                    tableCell: tableCell,
                    changes: &changes
                )
            }
        }
    }

    private func appendInlineContent(
        in text: NSString,
        range: NSRange,
        offset: Int,
        selection: NSRange,
        depth: Int,
        tableCell: Bool,
        changes: inout ClipboardTextChanges
    ) {
        let body = text.substring(with: range)
        guard body.utf8.contains(where: { "*_~^=[$<\\`!:".utf8.contains($0) }) else { return }
        for span in parser.parseInlineSpans(body) {
            appendInline(
                span,
                in: body as NSString,
                offset: offset + range.location,
                selection: selection,
                depth: depth,
                tableCell: tableCell,
                changes: &changes
            )
        }
    }
}

import Foundation
import MarkdownCore

/// A callout inside a quote: `> > [!NOTE]`. The parser knows callouts at the first level only.
enum MarkdownQuotedAlert {
    /// The kind and the range of the `[!KIND]` that `content` starts with. `content` is a line
    /// without the markers of its quote.
    static func marker(in content: NSRange, source: NSString) -> (kind: MarkdownBlock.AlertKind, range: NSRange)? {
        let end = NSMaxRange(content)
        var start = content.location
        while start < end, [0x20, 0x09].contains(source.character(at: start)) { start += 1 }
        guard start + 2 < end, source.character(at: start) == 0x5B, source.character(at: start + 1) == 0x21 else {
            return nil
        }
        let close = source.range(of: "]", range: NSRange(location: start + 2, length: end - start - 2))
        guard close.location != NSNotFound else { return nil }
        let name = source.substring(with: NSRange(location: start + 2, length: close.location - start - 2))
        return MarkdownBlock.AlertKind(rawValue: name.trimmingCharacters(in: .whitespaces).lowercased())
            .map { ($0, NSRange(location: start, length: NSMaxRange(close) - start)) }
    }
}

/// One line of a quote or callout, as a part of the page.
struct MarkdownQuotedRow {
    /// The line with its line break.
    let line: NSRange
    /// The text after the markers, without the line break.
    let content: NSRange
    let depth: Int
    /// What the line is, or nil if it is empty.
    private(set) var role: MarkdownPageRhythm.Role?
    /// Lines of one piece of code or one table have the same number.
    private(set) var panel: Int?
    /// Where the callout starts that this line of a quote belongs to, and its depth.
    let nestedAlert: (start: Int, depth: Int)?

    /// All lines of one quote or callout.
    ///
    /// - Parameter code: The rows of each piece of code, from top to bottom.
    static func rows(
        in blocks: ArraySlice<MarkdownBlock>, code: [ClosedRange<Int>], isCallout: Bool,
        source: NSString, renderer: MarkdownAttributeRenderer, lists: inout MarkdownListIndent.DepthResolver
    ) -> [MarkdownQuotedRow] {
        var rows: [MarkdownQuotedRow] = []
        var nestedAlert: (start: Int, depth: Int)?
        var nextCode = 0
        var table: Int?
        for index in blocks.indices {
            let start = blocks[index].sourceRange.location
            let line = source.lineRange(for: NSRange(location: start, length: 0))
            let end = max(start, source.contentsEnd(ofLineAt: start))
            let markers = MarkdownBlockquote.markerRun(atLineStart: start, in: source)
            let contentStart = min(NSMaxRange(markers.range), end)
            let content = NSRange(location: contentStart, length: end - contentStart)
            while nextCode < code.count, code[nextCode].upperBound < index { nextCode += 1 }
            let piece = nextCode < code.count && code[nextCode].lowerBound <= index ? nextCode : nil

            if let alert = nestedAlert, markers.depth < alert.depth { nestedAlert = nil }
            let opensAlert = nestedAlert == nil && piece == nil && markers.depth > 1
                && MarkdownQuotedAlert.marker(in: content, source: source) != nil
            if opensAlert { nestedAlert = (start, markers.depth) }

            let role: MarkdownPageRhythm.Role?
            var panel: Int?
            if let piece {
                role = .panel
                panel = piece
            } else if opensAlert || isCallout && index == blocks.startIndex {
                role = .title
            } else {
                role = self.role(of: content, depth: markers.depth, source: source, renderer: renderer, lists: &lists)
                if role == .panel, let previous = rows.last, previous.role == .panel, previous.depth == markers.depth,
                   let table, previous.panel == table {
                    panel = table
                } else if role == .panel {
                    panel = -index - 1
                }
                table = panel
            }
            rows.append(MarkdownQuotedRow(
                line: line, content: content, depth: markers.depth, role: role, panel: panel, nestedAlert: nestedAlert
            ))
        }
        separateTextFromTables(in: &rows, source: source, lists: &lists)
        return rows
    }

    /// Lines with a pipe are a table only if they can be read as one, like those outside of quotes.
    private static func separateTextFromTables(
        in rows: inout [MarkdownQuotedRow], source: NSString, lists: inout MarkdownListIndent.DepthResolver
    ) {
        var start = 0
        while start < rows.count {
            guard rows[start].role == .panel, let panel = rows[start].panel, panel < 0 else {
                start += 1
                continue
            }
            var end = start + 1
            while end < rows.count, rows[end].panel == panel { end += 1 }
            let first = firstTableRow(in: rows[start..<end], source: source) ?? end
            for index in start..<first {
                let row = rows[index]
                let item = lists.enclosure(
                    ofLineAt: row.content.location, quoteDepth: row.depth, continuesText: true
                )
                rows[index].role = .text(inItem: item != nil)
                rows[index].panel = nil
            }
            start = end
        }
    }

    /// A line of text with a pipe can stand right above a table.
    private static func firstTableRow(in rows: ArraySlice<MarkdownQuotedRow>, source: NSString) -> Int? {
        guard rows.count > 1 else { return nil }
        let lines = rows.map { source.substring(with: $0.content) }
        var starts: [Int] = []
        var length = 0
        for line in lines {
            starts.append(length)
            length += line.utf16.count + 1
        }
        guard let last = starts.last, let table = MarkdownTableModel.parseTableBlock(
            text: lines.joined(separator: "\n"), cursorLocation: last, allowHeaderless: true
        ) else { return nil }
        return starts.firstIndex(of: table.blockRange.location).map { rows.startIndex + $0 }
    }

    private static func role(
        of content: NSRange, depth: Int, source: NSString, renderer: MarkdownAttributeRenderer,
        lists: inout MarkdownListIndent.DepthResolver
    ) -> MarkdownPageRhythm.Role? {
        guard source.rangeOfCharacter(from: .whitespaces.inverted, range: content).location != NSNotFound else {
            return nil
        }
        if let marker = MarkdownListMarkerGeometry(in: source, line: content) {
            return marker.hasSeparatingWhitespace ? .item : .text(inItem: false)
        }
        switch source.character(at: content.location) {
        case 0x20, 0x09, 0x23:
            let text = source.substring(with: content)
            if let heading = renderer.parser.parseATXHeadingLine(text), case .heading(let level) = heading.kind {
                return heading.hasHeadingSize(in: text as NSString) ? .heading(level: level) : .text(inItem: false)
            }
        default: break
        }
        if source.range(of: "|", range: content).location != NSNotFound,
           MarkdownTableLineClassifier.isTableContinuationLine(source.substring(with: content)) {
            return .panel
        }
        return .text(
            inItem: lists.enclosure(ofLineAt: content.location, quoteDepth: depth, continuesText: true) != nil
        )
    }
}

extension NSString {
    /// Where the line that holds `location` ends, without its line break.
    func contentsEnd(ofLineAt location: Int) -> Int {
        var end = 0
        getLineStart(nil, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
        return end
    }
}

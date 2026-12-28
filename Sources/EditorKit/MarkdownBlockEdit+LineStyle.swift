import Foundation
import MarkdownCore
import MarkdownRender

/// The commands that give whole lines a type. A line has one type at a time: the new marker takes
/// the place of the old one, behind the quote markers and the indentation of the line.
public extension MarkdownBlockEditor {
    static func unorderedListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        lineStyleEdit(.bulleted, source: text as NSString, selection: selectedRange)
    }

    static func orderedListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        lineStyleEdit(.numbered, source: text as NSString, selection: selectedRange)
    }

    static func taskListEdit(text: String, selectedRange: NSRange) -> MarkdownBlockEdit? {
        lineStyleEdit(.task, source: text as NSString, selection: selectedRange)
    }

    /// Level 0 makes body text.
    static func headingEdit(text: String, selectedRange: NSRange, level: Int) -> MarkdownBlockEdit? {
        guard (0...6).contains(level) else { return nil }
        return lineStyleEdit(level == 0 ? .body : .heading(level), source: text as NSString, selection: selectedRange)
    }

    /// The level of the `#` heading on a line, also in a quote or list item, or 0.
    static func headingLevel(onLineAt location: Int, in source: NSString) -> Int {
        guard location >= 0, location <= source.length else { return 0 }
        return MarkdownStyledLine(in: source, at: location).headingLevel
    }

    /// The type that the commands above give the line at `location` and what encloses it.
    static func lineType(at location: Int, in source: NSString) -> MarkdownLineType {
        guard location >= 0, location <= source.length else { return MarkdownLineType() }
        let line = MarkdownStyledLine(in: source, at: location)
        let list: MarkdownLineType.List? = line.task != nil
            ? .task
            : line.list.map { $0.numberRange == nil ? .bulleted : .numbered }
        let underline = line.underline(in: source).map { source.substring(with: $0.content).contains("=") ? 1 : 2 }
        return MarkdownLineType(
            headingLevel: line.heading == nil ? underline ?? 0 : line.headingLevel,
            list: list, isQuoted: line.quoteDepth > 0
        )
    }

    private static func lineStyleEdit(
        _ style: MarkdownLineStyler.Style, source: NSString, selection: NSRange
    ) -> MarkdownBlockEdit? {
        guard isValidSelectionRange(selection, in: source) else { return nil }
        if let marker = style.marker, let start = blankLineMarkerEdit(marker, in: source, selection: selection) {
            return start
        }
        let lines = affectedLineRange(in: source, selectedRange: selection)
        var styler = MarkdownLineStyler(style: style, source: source, lines: lines)
        styler.run()
        return wholeLineEdit(styler.edits, lines: lines, in: source, selection: selection)
    }

    /// Reports the whole lines, also when only their markers change. A selection from the start
    /// of a line starts at its text again.
    internal static func wholeLineEdit(
        _ edits: [MarkdownBlockEdit.SourceReplacement], lines: NSRange, in source: NSString, selection: NSRange
    ) -> MarkdownBlockEdit? {
        guard let first = edits.first, let last = edits.last else { return nil }
        var all = edits
        if first.range.location > lines.location {
            all.insert(.init(range: NSRange(location: lines.location, length: 0), text: ""), at: 0)
        }
        if NSMaxRange(last.range) < NSMaxRange(lines) {
            all.append(.init(range: NSRange(location: NSMaxRange(lines), length: 0), text: ""))
        }
        var selection = selection
        let line = MarkdownStyledLine(in: source, at: lines.location)
        if selection.length > 0, selection.location == lines.location, first.range.location <= line.textStart,
           NSMaxRange(selection) > line.textStart {
            selection = NSRange(location: line.textStart, length: NSMaxRange(selection) - line.textStart)
        }
        return MarkdownBlockEdit.replacing(all, in: source, preserving: selection)
    }

    /// Choosing a list or quote before typing starts it on the caret's empty line. Directly below
    /// a paragraph the marker needs its own line first: `- ` there would underline the paragraph
    /// and turn it into a heading.
    internal static func blankLineMarkerEdit(
        _ marker: String, in source: NSString, selection: NSRange
    ) -> MarkdownBlockEdit? {
        guard selection.length == 0 else { return nil }
        let line = MarkdownStyledLine(in: source, at: selection.location)
        guard line.isBlank else { return nil }
        var separator = ""
        if let above = line.previous(in: source), above.quoteDepth == line.quoteDepth, !above.isBlank,
           above.list == nil {
            separator = line.separator(from: above, in: source)
        }
        // In a quote, the separator completes the caret's line, and the marker goes on the next.
        let quote = line.quoteDepth > 0 && !separator.isEmpty ? source.substring(with: line.quote) : ""
        let range = quote.isEmpty ? line.content : NSUnionRange(line.quote, line.content)
        let replacement = separator + quote + marker
        return MarkdownBlockEdit(
            replacementRange: range,
            replacementString: replacement,
            selectedRangeAfterEdit: NSRange(location: range.location + replacement.utf16.count, length: 0)
        )
    }
}

/// What a line is, for controls that show it.
public struct MarkdownLineType: Equatable, Sendable {
    public enum List: Equatable, Sendable { case bulleted, numbered, task }

    public var headingLevel = 0
    public var list: List?
    public var isQuoted = false
}

/// Collects the edits for the selected lines, and for what is inside the list items among them:
/// it moves with the text of its item, so that it stays inside.
struct MarkdownLineStyler {
    enum Style: Equatable {
        case bulleted, numbered, task, heading(Int), body

        var marker: String? {
            switch self {
            case .bulleted: "- "
            case .numbered: "1. "
            case .task: "- [ ] "
            case .heading, .body: nil
            }
        }
    }

    private struct Item {
        let quoteDepth: Int
        let contentColumn: Int
        let shift: Int
    }

    let style: Style
    let source: NSString
    let lines: NSRange
    private(set) var edits: [MarkdownBlockEdit.SourceReplacement] = []
    private var items: [Item] = []
    private var numbers: [Int: Int] = [:]
    private var removes = false

    init(style: Style, source: NSString, lines: NSRange) {
        self.style = style
        self.source = source
        self.lines = lines
    }

    mutating func run() {
        var selected: [MarkdownStyledLine] = []
        var next: MarkdownStyledLine? = MarkdownStyledLine(in: source, at: lines.location)
        while let line = next, selected.isEmpty || line.range.location < NSMaxRange(lines) {
            selected.append(line)
            next = line.next(in: source)
        }
        let texts = selected.filter(\.isText)
        if texts.isEmpty, selected.count == 1, selected[0].isBlank, case .heading(let level) = style {
            return replace(selected[0].content, with: hashes(level))
        }
        // Choosing the type that every line has already removes it.
        removes = !texts.isEmpty && texts.allSatisfy(isStyled)

        var underline: Int?
        for line in selected where line.range.location != underline {
            if line.isBlank { continue }
            let shift = enter(line)
            guard line.isText else { indent(line, by: shift); continue }
            underline = apply(to: line, shift: shift, isFirst: line.range.location == lines.location)
        }
        if let underline { next = MarkdownStyledLine(in: source, at: underline).next(in: source) }
        while let line = next, !items.isEmpty {
            if !line.isBlank {
                let shift = enter(line)
                if items.isEmpty { break }
                indent(line, by: shift)
            }
            next = line.next(in: source)
        }
    }

    private func isStyled(_ line: MarkdownStyledLine) -> Bool {
        switch style {
        case .bulleted: line.list != nil && line.list?.numberRange == nil && line.task == nil
        case .numbered: line.list?.numberRange != nil && line.task == nil
        case .task: line.task != nil
        case .heading(let level): line.list == nil && line.headingLevel == level
        case .body: line.isPlainText && line.underline(in: source) == nil
        }
    }

    /// Leaves the items that end above `line`, and returns how far the one it is in has moved.
    private mutating func enter(_ line: MarkdownStyledLine) -> Int {
        while let item = items.last,
              item.quoteDepth != line.quoteDepth || item.contentColumn > line.indent.column { items.removeLast() }
        numbers = numbers.filter { $0.key <= line.indent.column }
        return items.last?.shift ?? 0
    }

    /// Returns the start of a heading underline that went with the line.
    private mutating func apply(to line: MarkdownStyledLine, shift: Int, isFirst: Bool) -> Int? {
        let column = max(0, line.indent.column + shift)
        let start = line.content.location
        switch style {
        case .heading, .body:
            guard !isStyled(line) else { indent(line, by: shift); return nil }
            var target = column
            if line.list != nil {
                target = !items.isEmpty || line.isInsideItem(in: source) ? column : 0
                if style != .body { target = min(3, target) }
            }
            if style == .body, isFirst { separate(line) }
            var marker = ""
            if case .heading(let level) = style { marker = hashes(level) }
            let end = line.heading.map { NSMaxRange($0.marker) } ?? line.textStart
            replace(NSRange(location: start, length: end - start), with: spaces(target) + marker)
            enterItem(of: line, contentColumn: target)
            return finish(line, separatesNext: style == .body && (line.heading != nil || line.list == nil))

        case .bulleted, .numbered, .task:
            if isStyled(line) {
                if let digits = line.list?.numberRange { numbers[column] = Int(source.substring(with: digits)) }
                guard removes else { indent(line, by: shift); return nil }
                return remove(line, column: column, isFirst: isFirst)
            }
            return addMarker(to: line, column: column, shift: shift)
        }
    }

    private mutating func remove(_ line: MarkdownStyledLine, column: Int, isFirst: Bool) -> Int? {
        let start = line.content.location
        // Numbering does not depend on completion. Without its checkbox, the item is numbered.
        if let task = line.task, task.list.numberRange != nil {
            indent(line, by: column - line.indent.column)
            replace(NSRange(
                location: task.checkboxRange.location,
                length: task.contentRange.location - task.checkboxRange.location
            ), with: "")
            return nil
        }
        let target = !items.isEmpty || line.isInsideItem(in: source) ? column : 0
        if isFirst, line.heading == nil { separate(line) }
        replace(NSRange(location: start, length: line.textStart - start), with: spaces(target))
        enterItem(of: line, contentColumn: target)
        return nil
    }

    private mutating func addMarker(to line: MarkdownStyledLine, column: Int, shift: Int) -> Int? {
        let start = line.content.location
        if style == .task, let list = line.list {
            indent(line, by: shift)
            replace(
                NSRange(location: list.contentLocation, length: 0),
                with: list.hasSeparatingWhitespace ? "[ ] " : " [ ] "
            )
            return nil
        }
        let marker = style == .task ? "- [ ] " : listMarker(for: line, column: column)
        var end = line.heading.map { NSMaxRange($0.marker) } ?? line.textStart
        if let list = line.list {
            // A numbered task and a bulleted one keep their checkbox when they change places.
            let keepsCheckbox = (list.numberRange == nil) == (style == .numbered)
            end = keepsCheckbox ? list.contentLocation : line.textStart
        }
        replace(NSRange(location: start, length: end - start), with: spaces(column) + marker)
        enterItem(of: line, contentColumn: column + marker.utf16.count)
        return line.list == nil ? finish(line, separatesNext: true) : nil
    }

    /// The marker of the neighboring items, so that the line joins their list.
    private mutating func listMarker(for line: MarkdownStyledLine, column: Int) -> String {
        let above = line.sibling(in: source, above: true)
        let sibling = [above, line.sibling(in: source, above: false)].compactMap(\.self)
            .first { ($0.numberRange != nil) == (style == .numbered) }
        let delimiter = sibling.flatMap { UnicodeScalar($0.delimiter) }.map(String.init)
        guard style == .numbered else { return (delimiter ?? "-") + " " }
        let previous = numbers[column] ?? above?.numberRange.flatMap { Int(source.substring(with: $0)) }
        let number = previous.map { MarkdownListMarkerGeometry.orderedNumber(at: 1, startingAt: $0) } ?? 1
        numbers[column] = number
        return "\(number)\(delimiter ?? ".") "
    }

    /// Removes a closing `#` run or the underline of a heading, and keeps the line below apart.
    private mutating func finish(_ line: MarkdownStyledLine, separatesNext: Bool) -> Int? {
        if let heading = line.heading {
            replace(NSRange(
                location: NSMaxRange(heading.text), length: NSMaxRange(line.content) - NSMaxRange(heading.text)
            ), with: "")
        }
        let underline = line.underline(in: source)
        if let underline {
            replace(NSRange(
                location: NSMaxRange(line.content), length: NSMaxRange(underline.content) - NSMaxRange(line.content)
            ), with: "")
        }
        let last = underline ?? line
        if separatesNext, NSMaxRange(last.range) >= NSMaxRange(lines), let next = last.next(in: source),
           next.isPlainText, next.quoteDepth == line.quoteDepth {
            replace(NSRange(location: next.range.location, length: 0), with: next.separator(from: last, in: source))
        }
        return underline?.range.location
    }

    private mutating func separate(_ line: MarkdownStyledLine) {
        replace(NSRange(location: line.range.location, length: 0), with: line.separatorAbove(in: source))
    }

    private mutating func enterItem(of line: MarkdownStyledLine, contentColumn: Int) {
        guard let list = line.list else { return }
        items.append(Item(
            quoteDepth: line.quoteDepth, contentColumn: list.contentColumn, shift: contentColumn - list.contentColumn
        ))
    }

    private mutating func indent(_ line: MarkdownStyledLine, by shift: Int) {
        guard shift != 0 else { return }
        replace(
            NSRange(location: line.content.location, length: line.indent.length),
            with: spaces(max(0, line.indent.column + shift))
        )
    }

    private mutating func replace(_ range: NSRange, with text: String) {
        guard range.length > 0 || !text.isEmpty else { return }
        edits.append(.init(range: range, text: text))
    }

    private func spaces(_ count: Int) -> String { String(repeating: " ", count: count) }
    private func hashes(_ level: Int) -> String { String(repeating: "#", count: level) + " " }
}

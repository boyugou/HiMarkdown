import Foundation
import MarkdownRender

extension HTMLMarkdownRenderer {
    /// Renders an HTML `<table>` as a Markdown pipe table. The first row supplies
    /// the header (Markdown requires one); column alignment comes from the
    /// header cells' `align` attribute or `text-align` style. A table with no
    /// rows degrades to the converted text of its contents.
    func renderTable(_ children: [HTMLNode]) -> [String] {
        let rows = tableRows(children)
        guard let header = rows.first else { return renderBlocks(children) }

        let columnCount = rows.map(\.cells.count).max() ?? header.cells.count
        guard columnCount > 0 else { return renderBlocks(children) }
        containsTable = true

        func rowLine(_ cells: [String]) -> String {
            let padded = (0..<columnCount).map { $0 < cells.count ? cells[$0] : "" }
            return "| " + padded.joined(separator: " | ") + " |"
        }

        let alignments = (0..<columnCount).map { index -> CellAlignment in
            index < header.alignments.count ? header.alignments[index] : .none
        }
        var lines = [rowLine(header.cells), rowLine(alignments.map { $0.separator })]
        for row in rows.dropFirst() { lines.append(rowLine(row.cells)) }
        return [lines.joined(separator: "\n")]
    }

    enum CellAlignment {
        case none, left, center, right
        var separator: String {
            switch self {
            case .none: return "---"
            case .left: return ":---"
            case .center: return ":---:"
            case .right: return "---:"
            }
        }
    }

    func tableRows(_ nodes: [HTMLNode]) -> [(cells: [String], alignments: [CellAlignment])] {
        var rows: [(cells: [String], alignments: [CellAlignment])] = []
        func walk(_ nodes: [HTMLNode]) {
            for node in nodes {
                guard case let .element(name, _, children) = node else { continue }
                switch name {
                case "tr":
                    let cellNodes = children.filter {
                        if case let .element(n, _, _) = $0 { return n == "td" || n == "th" }
                        return false
                    }
                    // A colspan-n cell occupies n grid columns; pad with
                    // empties so the following cells keep their columns
                    // instead of shifting left.
                    var cells: [String] = []
                    var alignments: [CellAlignment] = []
                    for cellNode in cellNodes {
                        cells.append(cellText(cellNode))
                        alignments.append(cellAlignment(cellNode))
                        for _ in 1..<max(1, columnSpan(of: cellNode)) {
                            cells.append("")
                            alignments.append(.none)
                        }
                    }
                    rows.append((cells, alignments))
                case "thead", "tbody", "tfoot":
                    walk(children)
                default:
                    walk(children)
                }
            }
        }
        walk(nodes)
        return rows
    }

    private func columnSpan(of node: HTMLNode) -> Int {
        guard case let .element(_, attributes, _) = node,
              let raw = attributes["colspan"], let span = Int(raw) else { return 1 }
        return min(max(span, 1), 100)
    }

    func cellText(_ node: HTMLNode) -> String {
        guard case let .element(_, _, children) = node else { return "" }
        let inline = renderInline(children).trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: Self.hardBreak, with: "<br>")
        return MarkdownTableModel.sourceCell(forDisplayText: inline)
    }

    func cellAlignment(_ node: HTMLNode) -> CellAlignment {
        guard case let .element(_, attributes, _) = node else { return .none }
        // Read the `text-align` declaration as a parsed CSS property (not a raw
        // substring), so `padding-left` / `border-right` / `margin-left` and the
        // like cannot spoof an alignment. The presentational `align` attribute is
        // a direct keyword; the CSS declaration takes precedence over it.
        let style = (attributes["style"] ?? "").lowercased()
        let keyword = inlineStyleValue("text-align", in: style)
            ?? (attributes["align"] ?? "").lowercased()
        switch keyword.split(separator: " ").first.map(String.init) ?? keyword {
        case "center": return .center
        case "right": return .right
        case "left": return .left
        default: return .none
        }
    }

    /// Renders an HTML `<dl>` as a PHP-Markdown-Extra definition list:
    /// each `<dt>` becomes a term line, each `<dd>` a `: definition` line.
    /// The native parser recognises that syntax, so the round-trip preserves
    /// the list rather than flattening term and definition into a single run.
    func renderDefinitionList(_ children: [HTMLNode]) -> String {
        var lines: [String] = []
        for node in children {
            guard case let .element(name, _, itemChildren) = node else { continue }
            let inline = finalizeParagraph(
                renderInline(itemChildren),
                hardBreaksAsSpace: true,
                escapeBlockMarkers: false
            )
            switch name {
            case "dt":
                if !inline.isEmpty { lines.append(inline) }
            case "dd":
                lines.append(": " + inline)
            default:
                continue
            }
        }
        return lines.joined(separator: "\n")
    }

    func renderCodeBlock(_ children: [HTMLNode], preAttributes: [String: String] = [:]) -> String {
        var language = ""
        if case let .element(name, attributes, _)? = children.first(where: {
            if case .element = $0 { return true } else { return false }
        }), name == "code" {
            language = codeLanguage(from: attributes["class"] ?? "")
        }
        // Highlighters that omit an inner `<code>` put the language class on the
        // `<pre>` itself (e.g. `<pre class="language-swift">`); fall back to it so
        // the fence info string is not silently dropped.
        if language.isEmpty {
            language = codeLanguage(from: preAttributes["class"] ?? "")
        }
        var body = rawText(children)
        // HTML's <pre>/<textarea> parsing ignores a single newline that
        // immediately starts the content (highlighters emit one right after the
        // opening tag); otherwise it surfaces as a spurious blank first code line.
        if body.hasPrefix("\r\n") { body.removeFirst(2) }
        else if body.hasPrefix("\n") { body.removeFirst() }
        let trimmed = body.hasSuffix("\n") ? String(body.dropLast()) : body
        // The fence must be longer than the longest backtick run in the body, or
        // a ``` line inside the code would close the block early (CommonMark: a
        // closing fence need only match the opening length). Mirrors the inline
        // `renderInlineCode` fence-widening.
        var longest = 0, current = 0
        for character in trimmed {
            current = character == "`" ? current + 1 : 0
            longest = max(longest, current)
        }
        let fence = String(repeating: "`", count: max(3, longest + 1))
        return "\(fence)\(language)\n\(trimmed)\n\(fence)"
    }

    /// If `children` open with `<input type="checkbox" [checked]>`, returns the
    /// matching `[ ]` / `[x]` task-list marker and the remaining children;
    /// otherwise returns an empty marker and the children unchanged.
    func taskListMarkup(in children: [HTMLNode]) -> (marker: String, rest: [HTMLNode]) {
        // Skip a leading whitespace-only text node so the `<input>` does not
        // miss being detected.
        var cursor = 0
        while cursor < children.count,
              case let .text(value) = children[cursor],
              value.allSatisfy({ $0.isWhitespace }) {
            cursor += 1
        }
        guard cursor < children.count,
              case let .element(name, attributes, inner) = children[cursor] else {
            return ("", children)
        }
        if name == "p" {
            // Loose list items wrap the checkbox and its label in a paragraph.
            let (marker, rest) = taskListMarkup(in: inner)
            guard !marker.isEmpty else { return ("", children) }
            var content = children
            content[cursor] = .element(name: name, attributes: attributes, children: rest)
            return (marker, content)
        }
        guard name == "input", attributes["type"]?.lowercased() == "checkbox" else { return ("", children) }
        let checked = attributes["checked"] != nil
        return (checked ? "[x] " : "[ ] ", Array(children[(cursor + 1)...]))
    }

    func codeLanguage(from cssClass: String) -> String {
        for token in cssClass.split(separator: " ") {
            if token.hasPrefix("language-") { return String(token.dropFirst("language-".count)) }
            if token.hasPrefix("lang-") { return String(token.dropFirst("lang-".count)) }
        }
        return ""
    }

    /// True when a rendered block's first non-empty line is a list item (so it
    /// re-parses as its own list rather than as a continuation), used to decide
    /// whether a preceding blank line separator is needed inside a list item.
    private func blockBeginsWithListMarker(_ block: String) -> Bool {
        guard let line = block.components(separatedBy: "\n").first(where: { !$0.isEmpty }) else { return false }
        let trimmed = Substring(line).drop(while: { $0 == " " })
        if let first = trimmed.first, first == "-" || first == "*" || first == "+" {
            return trimmed.dropFirst().first == " "
        }
        let digits = trimmed.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return false }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard let delimiter = afterDigits.first, delimiter == "." || delimiter == ")" else { return false }
        return afterDigits.dropFirst().first == " "
    }

    func renderList(_ children: [HTMLNode], ordered: Bool, start: Int) -> String {
        var lines: [String] = []
        var number = start
        for child in children {
            guard case let .element(name, _, itemChildren) = child, name == "li" else { continue }
            // Rendered HTML commonly serializes task list items as `<li><input
            // type="checkbox" [checked] disabled> ...</li>`; pulling the checkbox state out
            // here promotes the item back to `- [ ]` / `- [x]` syntax so the
            // native parser re-recognises it as a task list.
            let (taskMarker, content) = taskListMarkup(in: itemChildren)
            let marker = (ordered ? "\(number). " : "- ") + taskMarker
            let indent = String(repeating: " ", count: marker.count)
            let blocks = renderBlocks(content)
            if blocks.isEmpty {
                lines.append(String(marker.dropLast()))
            } else {
                let firstLines = blocks[0].components(separatedBy: "\n")
                lines.append(marker + (firstLines.first ?? ""))
                for line in firstLines.dropFirst() { lines.append(line.isEmpty ? "" : indent + line) }
                for block in blocks.dropFirst() {
                    // Separate block-level children with a blank line, or the next
                    // block's indented lines re-parse as a lazy continuation of the
                    // previous paragraph and the two collapse into one. A nested
                    // list is the exception: it already parses as its own block
                    // without a blank line, and inserting one would turn a tight
                    // list loose.
                    if !blockBeginsWithListMarker(block) { lines.append("") }
                    for line in block.components(separatedBy: "\n") {
                        lines.append(line.isEmpty ? "" : indent + line)
                    }
                }
            }
            if ordered { number += 1 }
        }
        return lines.joined(separator: "\n")
    }
}

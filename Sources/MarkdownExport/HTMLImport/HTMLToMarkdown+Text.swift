import Foundation

extension HTMLMarkdownRenderer {
    // MARK: - Text helpers

    func collapseWhitespace(_ text: String) -> String {
        var result = ""
        var inWhitespace = false
        for char in text {
            if char == " " || char == "\t" || char == "\n" || char == "\r" || char == "\u{00A0}" {
                if !inWhitespace { result.append(" ") }
                inWhitespace = true
            } else {
                result.append(char)
                inWhitespace = false
            }
        }
        return result
    }

    /// Renders a `<ruby>` element to the `<ruby>BASE<rt>READING</rt></ruby>`
    /// form the native parser recognizes. BASE is the concatenated non-`<rt>`
    /// content (any `<rb>` wrappers and bare text); READING is the `<rt>` text.
    /// `<rp>` fallback parentheses are dropped. Both are reduced to plain text
    /// so neither contains a nested `<`, which the parser's regex forbids. When
    /// no reading is present the base is emitted as plain text.
    func renderRuby(_ children: [HTMLNode]) -> String {
        var base = ""
        var reading = ""
        for node in children {
            switch node {
            case let .text(value):
                base += value
            case let .element(name, _, grandchildren):
                switch name {
                case "rt": reading += rawText(grandchildren)
                case "rp": break
                default: base += rawText([node])
                }
            }
        }
        let trimmedBase = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedReading = reading.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBase.isEmpty, !trimmedReading.isEmpty else { return trimmedBase }
        return "<ruby>\(trimmedBase)<rt>\(trimmedReading)</rt></ruby>"
    }

    func rawText(_ nodes: [HTMLNode]) -> String {
        nodes.map { node -> String in
            switch node {
            case let .text(value): return value
            case let .element(_, _, children): return rawText(children)
            }
        }.joined()
    }

    func finalizeParagraph(
        _ assembled: String,
        hardBreaksAsSpace: Bool = false,
        escapeBlockMarkers: Bool = true
    ) -> String {
        var text = assembled
        text = text.trimmingCharacters(in: .whitespaces)
        let replacement = hardBreaksAsSpace ? " " : "  \n"
        text = text.replacingOccurrences(of: Self.hardBreak, with: replacement)
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard escapeBlockMarkers, !text.isEmpty else { return text }
        // Each physical line that opens with a block marker would be re-parsed
        // as a list/heading/quote/rule; backslash-escape the marker so the line
        // stays the paragraph text the source HTML intended.
        return text
            .components(separatedBy: "\n")
            .map { escapeLeadingBlockMarker($0) }
            .joined(separator: "\n")
    }

    /// Backslash-escapes Markdown inline punctuation in HTML text content so it
    /// renders literally rather than re-parsing as emphasis/code/link/highlight
    /// markup or an allow-listed inline HTML tag.
    ///
    /// Most punctuation is always escaped; three classes get context-sensitive
    /// treatment so prose text isn't needlessly littered with backslashes:
    /// - `_` is escaped only at word boundaries (CommonMark's intraword rule
    ///   lets `snake_case` render literally), so intraword `_` stays clean.
    /// - `=` is escaped only inside a run of two or more (`==x==` is highlight);
    ///   a lone `=` ("a = b") is left alone.
    /// - `<` is escaped only when it opens an allow-listed inline tag token
    ///   (`<kbd>`, `</u>`, ...); other `<` (e.g. "a < b") is left alone.
    func escapeInlineText(_ text: String) -> String {
        let alwaysEscape: Set<Character> = ["\\", "`", "*", "[", "]", "~"]
        let needsEscape = text.contains { alwaysEscape.contains($0) || $0 == "_" || $0 == "=" || $0 == "<" }
        guard needsEscape else { return text }
        let chars = Array(text)
        var result = ""
        for index in chars.indices {
            let char = chars[index]
            if alwaysEscape.contains(char) {
                result.append("\\")
                result.append(char)
                continue
            }
            switch char {
            case "_":
                let prevIsWord = index > 0 && isUnderscoreWordChar(chars[index - 1])
                let nextIsWord = index + 1 < chars.count && isUnderscoreWordChar(chars[index + 1])
                if !(prevIsWord && nextIsWord) { result.append("\\") }
            case "=":
                let prevIsEquals = index > 0 && chars[index - 1] == "="
                let nextIsEquals = index + 1 < chars.count && chars[index + 1] == "="
                if prevIsEquals || nextIsEquals { result.append("\\") }
            case "<":
                if startsAllowListedInlineTag(chars, at: index) { result.append("\\") }
            default:
                break
            }
            result.append(char)
        }
        return result
    }

    /// CommonMark's intraword-underscore class: letters, digits, and `_` itself.
    private func isUnderscoreWordChar(_ char: Character) -> Bool {
        char.isLetter || char.isNumber || char == "_"
    }

    /// Inline HTML tag names the Markdown parser re-parses verbatim, so a literal
    /// `<kbd>` in HTML text content would round-trip into a styled element rather
    /// than the intended characters. Mirrors the parser's allow-list (`<u>` plus
    /// `MarkdownParser+InlineHTML`'s paired set).
    private static let allowListedInlineTagNames: Set<String> =
        ["u", "kbd", "mark", "sub", "sup", "ins", "samp"]

    /// Whether a `<` at `index` begins an allow-listed inline tag token -
    /// `<tag>` or `</tag>` (case-insensitive) for a name in
    /// `allowListedInlineTagNames`. Used to escape only those `<`, leaving
    /// arithmetic/comparison `<` in prose untouched.
    private func startsAllowListedInlineTag(_ chars: [Character], at index: Int) -> Bool {
        var cursor = index + 1
        if cursor < chars.count, chars[cursor] == "/" { cursor += 1 }
        var name = ""
        while cursor < chars.count, chars[cursor].isLetter {
            name.append(chars[cursor])
            cursor += 1
        }
        if name.lowercased() == "br", chars[index + 1] != "/" {
            while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
            if cursor < chars.count, chars[cursor] == "/" { cursor += 1 }
            return cursor < chars.count && chars[cursor] == ">"
        }
        guard cursor < chars.count, chars[cursor] == ">", !name.isEmpty else { return false }
        return Self.allowListedInlineTagNames.contains(name.lowercased())
    }

    private func escapeLeadingBlockMarker(_ line: String) -> String {
        let chars = Array(line)
        var leadingSpaces = 0
        while leadingSpaces < chars.count, chars[leadingSpaces] == " " { leadingSpaces += 1 }
        guard leadingSpaces < chars.count else { return line }
        let prefix = String(chars[0..<leadingSpaces])
        let rest = Array(chars[leadingSpaces...])

        // Thematic break / setext underline: a line of only `-` or `_` (3+).
        let trimmedRest = String(rest).trimmingCharacters(in: .whitespaces)
        if trimmedRest.count >= 3, Set(trimmedRest) == ["-"] || Set(trimmedRest) == ["_"] {
            return prefix + "\\" + String(rest)
        }
        // ATX heading or blockquote.
        if rest[0] == "#" || rest[0] == ">" {
            return prefix + "\\" + String(rest)
        }
        // Unordered list marker (`-`/`+` then space); `*` is already escaped inline.
        if (rest[0] == "-" || rest[0] == "+"), rest.count > 1, rest[1] == " " {
            return prefix + "\\" + String(rest)
        }
        // Ordered list marker (`digits` then `.`/`)` then space).
        var digitEnd = 0
        while digitEnd < rest.count, rest[digitEnd].isNumber { digitEnd += 1 }
        if digitEnd > 0, digitEnd + 1 < rest.count,
           rest[digitEnd] == "." || rest[digitEnd] == ")", rest[digitEnd + 1] == " " {
            return prefix + String(rest[0..<digitEnd]) + "\\" + String(rest[digitEnd...])
        }
        return line
    }
}

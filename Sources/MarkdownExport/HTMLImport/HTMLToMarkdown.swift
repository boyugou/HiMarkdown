import Foundation

/// Converts an HTML fragment (typically the `.html` flavor of a pasteboard
/// payload copied from a web page) into Markdown source. The conversion is a
/// pure string transformation so it can be exercised without a running editor.
///
/// The supported element set mirrors the constructs the editor itself renders:
/// headings, emphasis/strong/strikethrough, inline code and `<pre>` code
/// blocks, links and images, ordered/unordered lists (including nesting),
/// blockquotes, thematic breaks, tables (as Markdown pipe tables), and
/// paragraph/`<br>` block structure. Unknown elements are transparent (their
/// children are still converted); `<script>`, `<style>`, and `<head>` subtrees
/// are dropped. HTML entities (named and numeric) are decoded in text content.
public enum HTMLToMarkdown {
    /// Returns the Markdown rendering of `html`, or `nil` when the input has no
    /// element markup worth converting (the caller can then fall back to the
    /// plain-text pasteboard flavor).
    public static func convert(_ html: String) -> String? {
        convertFragment(html)?.markdown
    }

    /// Whether the rendered fragment includes a grid is used to choose between
    /// rich HTML and a spreadsheet's alternate tab-separated representation.
    public static func convertFragment(_ html: String) -> (markdown: String, containsTable: Bool)? {
        guard html.contains("<") else { return nil }
        let tokens = HTMLTokenizer.tokenize(html)
        guard tokens.contains(where: { if case .startTag = $0 { return true } else { return false } }) else {
            return nil
        }
        let tree = HTMLTreeBuilder.build(from: tokens)
        let renderer = HTMLMarkdownRenderer()
        let markdown = renderer.render(tree)
        let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : (trimmed, renderer.containsTable)
    }
}

/// A lexical token produced by `HTMLTokenizer`.
enum HTMLToken: Equatable {
    case startTag(name: String, attributes: [String: String], selfClosing: Bool)
    case endTag(name: String)
    case text(String)
}

/// A tolerant HTML tokenizer. It never throws: malformed markup is recovered by
/// emitting best-effort tokens (an unterminated tag becomes text, stray `<` is
/// treated literally). Tag and attribute names are lowercased.
enum HTMLTokenizer {
    static func tokenize(_ html: String) -> [HTMLToken] {
        var tokens: [HTMLToken] = []
        let scalars = Array(html)
        var index = 0
        var textBuffer = ""

        func flushText() {
            if !textBuffer.isEmpty {
                tokens.append(.text(HTMLEntities.decode(textBuffer)))
                textBuffer = ""
            }
        }

        while index < scalars.count {
            let char = scalars[index]
            guard char == "<" else {
                textBuffer.append(char)
                index += 1
                continue
            }

            // Comment / CDATA / doctype: skip to the matching terminator.
            if matches(scalars, at: index, prefix: "<!--") {
                index = skipUntil(scalars, from: index + 4, terminator: "-->") ?? scalars.count
                continue
            }
            if index + 1 < scalars.count, scalars[index + 1] == "!" || scalars[index + 1] == "?" {
                index = (firstIndex(of: ">", in: scalars, from: index + 1).map { $0 + 1 }) ?? scalars.count
                continue
            }

            guard let tagEnd = firstIndex(of: ">", in: scalars, from: index + 1) else {
                // Unterminated `<` — treat the rest as literal text.
                textBuffer.append(contentsOf: scalars[index...])
                index = scalars.count
                continue
            }

            flushText()
            let raw = String(scalars[(index + 1)..<tagEnd])
            if let token = parseTag(raw) {
                tokens.append(token)
                // These elements carry no imported content. Read through the
                // closing tag so literal '<' in a title cannot consume it.
                if case let .startTag(name, _, selfClosing) = token,
                   (name == "script" || name == "style" || name == "title"), !selfClosing {
                    let spelling = raw.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
                    index = skipRawElement(scalars, from: tagEnd + 1, tag: name, spelling: spelling, into: &tokens)
                    continue
                }
            }
            index = tagEnd + 1
        }

        flushText()
        return tokens
    }

    /// Parses the inside of a `<...>` (without the angle brackets) into a tag
    /// token, or `nil` for an empty/`<>` tag.
    private static func parseTag(_ raw: String) -> HTMLToken? {
        var body = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return nil }

        if body.hasPrefix("/") {
            let name = body.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return name.isEmpty ? nil : .endTag(name: tagName(name))
        }

        var selfClosing = false
        if body.hasSuffix("/") {
            selfClosing = true
            body = String(body.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let (name, attributes) = parseNameAndAttributes(body)
        guard !name.isEmpty else { return nil }
        return .startTag(name: name, attributes: attributes, selfClosing: selfClosing)
    }

    private static func parseNameAndAttributes(_ body: String) -> (String, [String: String]) {
        let chars = Array(body)
        var cursor = 0
        var name = ""
        while cursor < chars.count, !chars[cursor].isWhitespace {
            name.append(chars[cursor])
            cursor += 1
        }
        name = tagName(name.lowercased())

        var attributes: [String: String] = [:]
        while cursor < chars.count {
            while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
            guard cursor < chars.count else { break }

            var attrName = ""
            while cursor < chars.count, !chars[cursor].isWhitespace, chars[cursor] != "=" {
                attrName.append(chars[cursor])
                cursor += 1
            }
            while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }

            guard cursor < chars.count, chars[cursor] == "=" else {
                if !attrName.isEmpty { attributes[attrName.lowercased()] = "" }
                continue
            }
            cursor += 1
            while cursor < chars.count, chars[cursor].isWhitespace { cursor += 1 }
            guard cursor < chars.count else { break }

            var value = ""
            if chars[cursor] == "\"" || chars[cursor] == "'" {
                let quote = chars[cursor]
                cursor += 1
                while cursor < chars.count, chars[cursor] != quote {
                    value.append(chars[cursor])
                    cursor += 1
                }
                if cursor < chars.count { cursor += 1 }
            } else {
                while cursor < chars.count, !chars[cursor].isWhitespace {
                    value.append(chars[cursor])
                    cursor += 1
                }
            }
            if !attrName.isEmpty {
                attributes[attrName.lowercased()] = HTMLEntities.decode(value)
            }
        }
        return (name, attributes)
    }

    /// Strips an optional `namespace:` prefix from a tag name (e.g. `o:p`).
    private static func tagName(_ name: String) -> String {
        guard let colon = name.lastIndex(of: ":"), colon != name.startIndex else { return name }
        return String(name[name.index(after: colon)...])
    }

    private static func skipRawElement(
        _ scalars: [Character],
        from start: Int,
        tag: String,
        spelling: String,
        into tokens: inout [HTMLToken]
    ) -> Int {
        let closing = "</" + spelling
        let closingLength = closing.count
        var cursor = start
        while cursor < scalars.count {
            let nameEnd = cursor + closingLength
            if nameEnd < scalars.count, matchesCaseInsensitive(scalars, at: cursor, prefix: closing) {
                let delimiter = scalars[nameEnd]
                guard delimiter == ">" || delimiter == "/" || delimiter.isWhitespace else {
                    cursor = nameEnd
                    continue
                }
                let end = (firstIndex(of: ">", in: scalars, from: nameEnd).map { $0 + 1 }) ?? scalars.count
                tokens.append(.endTag(name: tag))
                return end
            }
            cursor += 1
        }
        return scalars.count
    }

    private static func matches(_ scalars: [Character], at index: Int, prefix: String) -> Bool {
        let p = Array(prefix)
        guard index + p.count <= scalars.count else { return false }
        for offset in 0..<p.count where scalars[index + offset] != p[offset] { return false }
        return true
    }

    private static func matchesCaseInsensitive(_ scalars: [Character], at index: Int, prefix: String) -> Bool {
        let p = Array(prefix.lowercased())
        guard index + p.count <= scalars.count else { return false }
        for offset in 0..<p.count where Character(scalars[index + offset].lowercased()) != p[offset] {
            return false
        }
        return true
    }

    private static func firstIndex(of target: Character, in scalars: [Character], from start: Int) -> Int? {
        var cursor = start
        while cursor < scalars.count {
            if scalars[cursor] == target { return cursor }
            cursor += 1
        }
        return nil
    }

    private static func skipUntil(_ scalars: [Character], from start: Int, terminator: String) -> Int? {
        let t = Array(terminator)
        var cursor = start
        while cursor + t.count <= scalars.count {
            if matches(scalars, at: cursor, prefix: terminator) { return cursor + t.count }
            cursor += 1
        }
        return nil
    }
}

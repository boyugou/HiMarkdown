import Foundation

/// Converts the HTML5 fragment emitted by `MarkdownHTMLExporter.htmlBody` into
/// XML-parseable XHTML so it can be embedded in an EPUB content document.
///
/// The HTML exporter targets HTML5, which tolerates three shapes that XML
/// rejects:
///
/// - Unclosed void elements: `<br>`, `<hr>`, `<img …>`, `<input …>`, `<meta …>`,
///   `<col …>`, `<wbr>`. XML requires every empty element be self-closed.
/// - Bare boolean attributes: `disabled`, `checked` (no `="…"`). XML requires
///   every attribute carry a quoted value.
/// - Named character references beyond the five XML predefines
///   (`&amp; &lt; &gt; &quot; &apos;`): `escapeHTMLText` passes source entities
///   such as `&copy;` / `&nbsp;` through verbatim, which an XML parser flags as
///   an undeclared entity.
///
/// `normalize` rewrites the first two structurally and converts the third to
/// numeric character references, which XML always accepts. It does not parse
/// the markup as a tree — the exporter emits well-nested elements, so a
/// targeted lexical pass suffices and avoids a round-trip through an HTML
/// tree builder. Element/attribute *content* is already escaped by the HTML
/// exporter and is left untouched apart from entity normalization.
enum XHTMLWellFormedness {
    /// HTML void elements: self-closing in XHTML, never carrying an end tag.
    private static let voidElements: Set<String> = [
        "area", "base", "br", "col", "embed", "hr", "img",
        "input", "link", "meta", "param", "source", "track", "wbr"
    ]

    /// HTML boolean attributes the exporter can emit bare; expanded to
    /// `name="name"` so the attribute carries a value.
    private static let booleanAttributes: Set<String> = ["disabled", "checked", "selected", "readonly", "multiple"]

    static func normalize(_ html: String) -> String {
        let entitySafe = normalizeEntities(html)
        return rewriteTags(entitySafe)
    }

    // MARK: - Tag rewriting

    /// Walks the markup, copying text verbatim and rewriting each start/empty
    /// tag: void elements gain a trailing `/`, and bare boolean attributes gain
    /// a value. Tags inside `<pre>`/`<code>` text never appear because the
    /// exporter escapes their content, so a flat scan is safe.
    private static func rewriteTags(_ html: String) -> String {
        let characters = Array(html)
        var result = ""
        result.reserveCapacity(characters.count + 16)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "<" else {
                result.append(character)
                index += 1
                continue
            }
            // Pass comments, CDATA, and processing instructions through intact.
            if matches(characters, at: index, prefix: "<!--") {
                let end = scanThrough(characters, from: index, terminator: "-->")
                result += String(characters[index..<end])
                index = end
                continue
            }
            guard let tagEnd = indexOfTagEnd(characters, from: index) else {
                // No closing `>`: a stray `<`, already escaped upstream in text;
                // copy the rest verbatim.
                result += String(characters[index...])
                break
            }
            let raw = String(characters[index...tagEnd])
            result += rewriteSingleTag(raw)
            index = tagEnd + 1
        }
        return result
    }

    /// Rewrites one complete `<…>` token. End tags (`</x>`) and already
    /// self-closed tags pass through unchanged; start tags get boolean
    /// attributes expanded and, for void elements, a trailing `/` added.
    private static func rewriteSingleTag(_ tag: String) -> String {
        guard tag.hasPrefix("<"), tag.hasSuffix(">"), !tag.hasPrefix("</"), !tag.hasPrefix("<!") else {
            return tag
        }
        // Inner text between the angle brackets.
        let inner = String(tag.dropFirst().dropLast())
        let alreadySelfClosed = inner.hasSuffix("/")
        let core = alreadySelfClosed ? String(inner.dropLast()) : inner

        guard let name = elementName(core) else { return tag }
        let expanded = expandBooleanAttributes(core)
        let trimmed = expanded.trimmingCharacters(in: .whitespaces)

        if alreadySelfClosed {
            return "<\(trimmed)/>"
        }
        if voidElements.contains(name.lowercased()) {
            return "<\(trimmed)/>"
        }
        return "<\(trimmed)>"
    }

    /// The element name at the start of a tag's inner text (`img src="…"` →
    /// `img`). Returns `nil` when the token does not begin with a name char.
    private static func elementName(_ inner: String) -> String? {
        var name = ""
        for character in inner {
            if character == " " || character == "\t" || character == "\n" || character == "/" { break }
            name.append(character)
        }
        return name.isEmpty ? nil : name
    }

    /// Expands bare boolean attributes (`disabled` → `disabled="disabled"`)
    /// while leaving attributes that already carry a value untouched. Splits on
    /// whitespace that is not inside a quoted value.
    private static func expandBooleanAttributes(_ inner: String) -> String {
        let tokens = splitAttributes(inner)
        guard tokens.count > 1 else { return inner }
        var output = [tokens[0]] // element name
        for token in tokens.dropFirst() {
            if token.isEmpty { continue }
            if token.contains("=") {
                output.append(quotingUnquotedAttributeValue(token))
            } else if booleanAttributes.contains(token.lowercased()) {
                output.append("\(token)=\"\(token)\"")
            } else {
                // An unknown bare attribute would still be invalid XML; give it
                // an empty value so the document stays parseable.
                output.append("\(token)=\"\"")
            }
        }
        return output.joined(separator: " ")
    }

    /// Wraps an unquoted `name=value` attribute value in double quotes, escaping
    /// it as XML, so author-written raw HTML like `<p align=center>` becomes
    /// well-formed XHTML. An already-quoted value is kept as the author wrote it.
    private static func quotingUnquotedAttributeValue(_ token: String) -> String {
        guard let separator = token.firstIndex(of: "=") else { return token }
        let name = token[..<separator]
        let value = token[token.index(after: separator)...]
        if let first = value.first, first == "\"" || first == "'" {
            return token
        }
        return "\(name)=\"\(escapeXML(String(value)))\""
    }

    /// Splits a tag's inner text into the element name and attribute tokens,
    /// treating quoted regions as opaque so spaces inside `alt="a b"` do not
    /// split the attribute.
    private static func splitAttributes(_ inner: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var quote: Character? = nil
        for character in inner {
            if let active = quote {
                current.append(character)
                if character == active { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
                current.append(character)
            } else if character == " " || character == "\t" || character == "\n" {
                if !current.isEmpty { tokens.append(current); current = "" }
            } else {
                current.append(character)
            }
        }
        if !current.isEmpty { tokens.append(current) }
        return tokens
    }

    // MARK: - Entity normalization

    /// Replaces named character references other than the five XML predefines
    /// with numeric references the XML parser resolves without a DTD. Leaves
    /// `&amp;`/`&lt;`/`&gt;`/`&quot;`/`&apos;` and numeric references (`&#…;`,
    /// `&#x…;`) intact; a lone `&` that does not start a reference is escaped to
    /// `&amp;`.
    private static func normalizeEntities(_ html: String) -> String {
        let characters = Array(html)
        var result = ""
        result.reserveCapacity(characters.count)
        var index = 0
        while index < characters.count {
            let character = characters[index]
            guard character == "&" else {
                result.append(character)
                index += 1
                continue
            }
            if let (token, length) = entityToken(characters, from: index) {
                result += normalizedEntity(token)
                index += length
            } else {
                result += "&amp;"
                index += 1
            }
        }
        return result
    }

    /// The reference token starting at `&` (e.g. `&copy;`) and its character
    /// length, or `nil` when the run is not a well-formed reference shape.
    private static func entityToken(_ characters: [Character], from start: Int) -> (token: String, length: Int)? {
        var index = start + 1
        guard index < characters.count else { return nil }
        if characters[index] == "#" {
            index += 1
            let isHex = index < characters.count && (characters[index] == "x" || characters[index] == "X")
            if isHex { index += 1 }
            let digitsStart = index
            while index < characters.count, isHex ? characters[index].isHexDigit : characters[index].isNumber {
                index += 1
            }
            guard index > digitsStart, index < characters.count, characters[index] == ";" else { return nil }
            return (String(characters[start...index]), index - start + 1)
        }
        guard characters[index].isLetter else { return nil }
        let nameStart = index
        while index < characters.count, characters[index].isLetter || characters[index].isNumber {
            index += 1
        }
        guard index - nameStart <= 32, index < characters.count, characters[index] == ";" else { return nil }
        return (String(characters[start...index]), index - start + 1)
    }

    /// Maps a complete reference token to its XML-safe form: the five XML
    /// predefines and numeric references pass through; any other named
    /// reference becomes a numeric reference via its Unicode scalar, falling
    /// back to escaping the leading `&` when the name is unknown.
    private static func normalizedEntity(_ token: String) -> String {
        let xmlPredefined: Set<String> = ["&amp;", "&lt;", "&gt;", "&quot;", "&apos;"]
        if xmlPredefined.contains(token) { return token }
        if token.hasPrefix("&#") { return token }
        let name = String(token.dropFirst().dropLast())
        if let scalar = HTMLNamedEntities.scalar(for: name) {
            return "&#\(scalar);"
        }
        return "&amp;" + String(token.dropFirst())
    }

    // MARK: - Lexer helpers

    /// The index of the `>` closing the tag that opens at `start` (`<`), or
    /// `nil` when no `>` follows. Quoted attribute values are treated as opaque
    /// so a `>` inside `title=">"` does not end the tag early.
    private static func indexOfTagEnd(_ characters: [Character], from start: Int) -> Int? {
        var index = start + 1
        var quote: Character? = nil
        while index < characters.count {
            let character = characters[index]
            if let active = quote {
                if character == active { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == ">" {
                return index
            }
            index += 1
        }
        return nil
    }

    private static func matches(_ characters: [Character], at index: Int, prefix: String) -> Bool {
        let prefixChars = Array(prefix)
        guard index + prefixChars.count <= characters.count else { return false }
        for offset in 0..<prefixChars.count where characters[index + offset] != prefixChars[offset] {
            return false
        }
        return true
    }

    /// The index just past the first occurrence of `terminator` at or after
    /// `start`; the end of input when the terminator is absent.
    private static func scanThrough(_ characters: [Character], from start: Int, terminator: String) -> Int {
        let terminatorChars = Array(terminator)
        var index = start
        while index < characters.count {
            if matches(characters, at: index, prefix: terminator) {
                return index + terminatorChars.count
            }
            index += 1
        }
        return characters.count
    }
}

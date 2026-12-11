import Foundation

/// A minimal HTML DOM node: either an element with attributes and children, or
/// a run of decoded text.
indirect enum HTMLNode {
    case element(name: String, attributes: [String: String], children: [HTMLNode])
    case text(String)
}

/// Assembles a flat token stream into a node tree. Void elements never receive
/// children; block-level elements that browsers auto-close (`<p>`, `<li>`) are
/// closed implicitly when a sibling of the same kind opens, so unbalanced markup
/// from web clipboards still yields a sensible tree.
enum HTMLTreeBuilder {
    private static let voidElements: Set<String> = [
        "br", "img", "hr", "input", "meta", "link", "area", "base", "col", "embed", "source", "wbr"
    ]

    /// Maximum element nesting. Hostile clipboard HTML (e.g. tens of thousands of
    /// nested `<div>`) would otherwise build a tree so deep that the recursive
    /// renderer — and the recursive dealloc of `indirect enum HTMLNode` — overflow
    /// the stack (a paste-induced crash). Far beyond any real document; deeper
    /// start tags are dropped so their text still lands at the capped level.
    private static let maxDepth = 256

    static func build(from tokens: [HTMLToken]) -> [HTMLNode] {
        var rootChildren: [HTMLNode] = []
        var stack: [(name: String, attributes: [String: String], children: [HTMLNode])] = []

        func append(_ node: HTMLNode) {
            if stack.isEmpty {
                rootChildren.append(node)
            } else {
                stack[stack.count - 1].children.append(node)
            }
        }

        func closeTop() {
            guard let top = stack.popLast() else { return }
            append(.element(name: top.name, attributes: top.attributes, children: top.children))
        }

        for token in tokens {
            switch token {
            case let .text(value):
                if stack.last?.name == "head", value.contains(where: { !$0.isWhitespace }) {
                    closeTop()
                }
                append(.text(value))

            case let .startTag(name, attributes, selfClosing):
                if let topName = stack.last?.name, shouldImplicitlyClose(open: topName, before: name) {
                    closeTop()
                }
                if voidElements.contains(name) || selfClosing {
                    append(.element(name: name, attributes: attributes, children: []))
                    continue
                }
                // Drop nesting past the cap; its later end tag finds no match and
                // is ignored, so the tree stays bounded.
                guard stack.count < maxDepth else { continue }
                stack.append((name, attributes, []))

            case let .endTag(name):
                // Close up to and including the nearest matching open element.
                if let matchDepth = stack.lastIndex(where: { $0.name == name }) {
                    while stack.count > matchDepth { closeTop() }
                }
                // An end tag with no matching opener is ignored.
            }
        }

        while !stack.isEmpty { closeTop() }
        return rootChildren
    }

    /// The optional end-tag cases needed for document envelopes and fragments.
    private static func shouldImplicitlyClose(open: String, before next: String) -> Bool {
        switch open {
        case "li": return next == "li"
        case "p": return blockStarters.contains(next)
        case "head": return !headElements.contains(next)
        case "dt", "dd": return next == "dt" || next == "dd"
        default: return false
        }
    }

    private static let blockStarters: Set<String> = [
        "p", "ul", "ol", "div", "blockquote", "pre", "hr", "table",
        "h1", "h2", "h3", "h4", "h5", "h6"
    ]

    private static let headElements: Set<String> = [
        "base", "link", "meta", "noscript", "script", "style", "template", "title"
    ]
}

/// Decodes HTML character references (named and numeric) into their Unicode
/// text. Unknown references are left verbatim so no information is lost.
enum HTMLEntities {
    static func decode(_ input: String) -> String {
        guard input.contains("&") else { return input }
        var result = ""
        let chars = Array(input)
        var index = 0
        while index < chars.count {
            guard chars[index] == "&", let semicolon = nextSemicolon(chars, from: index) else {
                result.append(chars[index])
                index += 1
                continue
            }
            let body = String(chars[(index + 1)..<semicolon])
            if let decoded = decodeReference(body) {
                result.append(decoded)
                index = semicolon + 1
            } else {
                result.append(chars[index])
                index += 1
            }
        }
        return result
    }

    private static func nextSemicolon(_ chars: [Character], from start: Int) -> Int? {
        var cursor = start + 1
        // References are short; bail out if a `;` doesn't appear promptly.
        let limit = min(chars.count, start + 12)
        while cursor < limit {
            if chars[cursor] == ";" { return cursor }
            if chars[cursor].isWhitespace || chars[cursor] == "&" { return nil }
            cursor += 1
        }
        return nil
    }

    /// HTML5's numeric-character-reference rule: a code point in the C1 range
    /// 0x80-0x9F is remapped to its Windows-1252 equivalent (the typography that
    /// Word and legacy pages intend), not the invisible C1 control the bare
    /// number denotes. Code points in that range with no table entry pass
    /// through unchanged.
    private static func windows1252Remapped(_ value: UInt32) -> UInt32 {
        switch value {
        case 0x80: return 0x20AC
        case 0x82: return 0x201A
        case 0x83: return 0x0192
        case 0x84: return 0x201E
        case 0x85: return 0x2026
        case 0x86: return 0x2020
        case 0x87: return 0x2021
        case 0x88: return 0x02C6
        case 0x89: return 0x2030
        case 0x8A: return 0x0160
        case 0x8B: return 0x2039
        case 0x8C: return 0x0152
        case 0x8E: return 0x017D
        case 0x91: return 0x2018
        case 0x92: return 0x2019
        case 0x93: return 0x201C
        case 0x94: return 0x201D
        case 0x95: return 0x2022
        case 0x96: return 0x2013
        case 0x97: return 0x2014
        case 0x98: return 0x02DC
        case 0x99: return 0x2122
        case 0x9A: return 0x0161
        case 0x9B: return 0x203A
        case 0x9C: return 0x0153
        case 0x9E: return 0x017E
        case 0x9F: return 0x0178
        default: return value
        }
    }

    private static func decodeReference(_ body: String) -> Character? {
        guard !body.isEmpty else { return nil }
        if body.hasPrefix("#") {
            let digits = body.dropFirst()
            let scalarValue: UInt32?
            if digits.hasPrefix("x") || digits.hasPrefix("X") {
                scalarValue = UInt32(digits.dropFirst(), radix: 16)
            } else {
                scalarValue = UInt32(digits, radix: 10)
            }
            if let value = scalarValue, let scalar = Unicode.Scalar(windows1252Remapped(value)) {
                return Character(scalar)
            }
            return nil
        }
        if let known = named[body] {
            return known
        }
        // Fall back to the shared Latin-1/typography table (the one the XHTML
        // normalizer uses), so pasted `&eacute;` decodes instead of surviving
        // as literal entity text.
        if let scalarValue = HTMLNamedEntities.scalar(for: body),
           let scalar = Unicode.Scalar(scalarValue) {
            return Character(scalar)
        }
        return nil
    }

    // Only the five XML predefined names live here; everything else
    // resolves through the shared `HTMLNamedEntities` table above, so the
    // two cannot drift.
    private static let named: [String: Character] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'"
    ]
}

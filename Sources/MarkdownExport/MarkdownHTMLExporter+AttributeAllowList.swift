import Foundation
import MarkdownCore

// MARK: - Attribute allow-list (deny-by-default)

//
// `sanitizeRawHTMLBlock` historically stripped dangerous attributes by deny-list
// (on*, style, ping, background). A deny-list leaks whenever a new dangerous
// attribute is not on it (a security audit found several). This pass closes the
// whole class: for each surviving allow-listed tag it keeps ONLY known-safe
// attributes and drops everything else, quote-aware so a value like
// `data-x="onclick=foo"` is treated as one attribute (no false split). It runs
// alongside the existing deny strippers, which remain as a defense-in-depth
// backstop — so a bug here can only over-strip (benign), never re-admit a
// dangerous attribute.

/// Attribute names safe to emit on an allow-listed tag. URL-bearing names
/// (`href`/`src`/`poster`/`srcset`) are kept here and scheme-clamped later by
/// `sanitizingURLAttributes`. `data-*` and `aria-*` are allowed by prefix.
private let safeAttributeNames: Set<String> = [
    "id", "class", "title", "alt", "href", "src", "srcset", "poster", "sizes",
    "width", "height", "colspan", "rowspan", "headers", "scope", "abbr",
    "span", "start", "reversed", "value", "type", "datetime", "cite",
    "dir", "lang", "translate", "align", "valign", "open", "name", "rel",
    "target", "download", "controls", "loop", "muted", "autoplay", "preload",
    "label", "kind", "default", "media", "hidden", "role"
]

private func isAllowedAttributeName(_ name: String) -> Bool {
    let lower = name.lowercased()
    if lower.hasPrefix("data-") || lower.hasPrefix("aria-") { return true }
    return safeAttributeNames.contains(lower)
}

/// Rewrites each allow-listed tag to keep only allow-listed attributes. Tags that
/// are not allow-listed have already been escaped to text by
/// `escapingDisallowedTags`, so they no longer match here.
func keepingOnlyAllowedAttributes(in html: String) -> String {
    // Quote-aware tag body (see `htmlTagBodyPattern`): a literal `>` inside a
    // quoted attribute value must not end the tag early.
    let pattern = "<(/?)([a-zA-Z][a-zA-Z0-9-]*)(\(htmlTagBodyPattern))>"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return html }
    let ns = NSMutableString(string: html)
    let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
    for match in matches.reversed() {
        let name = ns.substring(with: match.range(at: 2)).lowercased()
        guard htmlEmissionSafeTags.contains(name) else { continue }
        let slash = ns.substring(with: match.range(at: 1))
        let attrRegion = ns.substring(with: match.range(at: 3))
        guard !attrRegion.isEmpty else { continue }
        let kept = filteredAttributeRegion(attrRegion)
        let rebuilt = "<\(slash)\(ns.substring(with: match.range(at: 2)))\(kept)>"
        if rebuilt != ns.substring(with: match.range) {
            ns.replaceCharacters(in: match.range, with: rebuilt)
        }
    }
    return ns as String
}

/// Tokenizes a tag's attribute region (everything after the element name, before
/// `>`) and returns it with only allow-listed attributes, each prefixed by one
/// space. Quote-aware: a quoted value can contain `=`, spaces, or `/` without
/// being mistaken for a new attribute, so `data-x="onclick=foo"` survives intact;
/// an unquoted value likewise keeps `/` (a URL value char), ending only at the
/// next whitespace.
private func filteredAttributeRegion(_ region: String) -> String {
    let chars = Array(region)
    let count = chars.count
    var i = 0
    var kept = ""
    func isSeparator(_ c: Character) -> Bool { c.isWhitespace || c == "/" }
    while i < count {
        while i < count, isSeparator(chars[i]) { i += 1 }
        guard i < count else { break }
        // Attribute name: up to whitespace, `=`, or `/`.
        let nameStart = i
        while i < count, !chars[i].isWhitespace, chars[i] != "=", chars[i] != "/" { i += 1 }
        let name = String(chars[nameStart..<i])
        // Optional `= value` (allowing whitespace around `=`).
        var hasValue = false
        var rawValue = ""
        var j = i
        while j < count, chars[j].isWhitespace { j += 1 }
        if j < count, chars[j] == "=" {
            hasValue = true
            j += 1
            while j < count, chars[j].isWhitespace { j += 1 }
            let valueStart = j
            if j < count, chars[j] == "\"" {
                j += 1
                while j < count, chars[j] != "\"" { j += 1 }
                if j < count { j += 1 }
            } else if j < count, chars[j] == "'" {
                j += 1
                while j < count, chars[j] != "'" { j += 1 }
                if j < count { j += 1 }
            } else {
                // An unquoted value ends at whitespace (the region never holds an
                // unquoted `>` — the tag already closed), so `/` is an ordinary
                // value character (HTML5): truncating at it mangled URLs like
                // `src=http://e.com/a.png` to `http:`.
                while j < count, !chars[j].isWhitespace { j += 1 }
            }
            rawValue = String(chars[valueStart..<j])
            i = j
        }
        if name.lowercased() == "style", let pageBreak = pageBreakAttribute(fromStyle: rawValue) {
            kept += pageBreak
            continue
        }
        guard !name.isEmpty, isAllowedAttributeName(name) else { continue }
        kept += hasValue ? " \(name)=\(rawValue)" : " \(name)"
    }
    return kept
}

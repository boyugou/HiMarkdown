import Foundation
import MarkdownCore

public func escapeHTML(_ string: String) -> String {
    var result = ""
    result.reserveCapacity(string.count)
    for character in string {
        switch character {
        case "&": result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        default: result.append(character)
        }
    }
    return result
}

/// Strips the shortest run of space/tab characters common to every non-blank
/// line — removing the list-content indent from a fenced body absorbed into a
/// list item (`   code` → `code`). Shared by the renderer (which emits the
/// stripped body for list-nested fences) and the export pre-renderers (which
/// must reproduce the same body to locate and inline math/diagram fences).
public func stripCommonLeadingIndent(_ text: String) -> String {
    let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
    let nonBlank = lines.filter { !$0.allSatisfy { $0 == " " || $0 == "\t" } }
    guard !nonBlank.isEmpty else { return text }
    let common = nonBlank.map { line -> Int in
        var n = 0
        for c in line { if c == " " || c == "\t" { n += 1 } else { break } }
        return n
    }.min() ?? 0
    guard common > 0 else { return text }
    return lines.map { String($0.dropFirst(min(common, $0.count))) }.joined(separator: "\n")
}

/// Like `escapeHTML`, but preserves well-formed HTML entities so prose such as
/// `&copy;` or `&#8212;` renders as its character rather than the literal text
/// `&copy;` (CommonMark recognizes entity references in text). A lone `&` that
/// does not begin an entity is still escaped to `&amp;`. Use this for prose
/// only — code spans/blocks keep `escapeHTML`, which escapes every `&`.
func escapeHTMLText(_ string: String) -> String {
    let characters = Array(string)
    var result = ""
    result.reserveCapacity(string.count)
    var index = 0
    while index < characters.count {
        let character = characters[index]
        switch character {
        case "&":
            if let length = htmlEntityLength(characters, from: index) {
                result.append(contentsOf: characters[index..<index + length])
                index += length
                continue
            }
            result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        default: result.append(character)
        }
        index += 1
    }
    return result
}

/// Character length of a well-formed HTML entity beginning at `start` (where
/// `characters[start]` is `&`): named (`&name;`), decimal (`&#123;`), or hex
/// (`&#x1F600;`). Returns `nil` when the run is not a valid entity shape.
private func htmlEntityLength(_ characters: [Character], from start: Int) -> Int? {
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
        return index - start + 1
    }

    guard characters[index].isLetter else { return nil }
    let nameStart = index
    while index < characters.count, characters[index].isLetter || characters[index].isNumber {
        index += 1
    }
    guard index - nameStart <= 32, index < characters.count, characters[index] == ";" else { return nil }
    return index - start + 1
}

func escapeAttribute(_ string: String) -> String {
    let characters = Array(string)
    var result = ""
    result.reserveCapacity(string.count)
    var index = 0
    while index < characters.count {
        let character = characters[index]
        switch character {
        case "&":
            // Preserve an already-well-formed entity (e.g. `&amp;` in an href)
            // rather than double-escaping it to `&amp;amp;`.
            if let length = htmlEntityLength(characters, from: index) {
                result.append(contentsOf: characters[index..<index + length])
                index += length
                continue
            }
            result += "&amp;"
        case "<": result += "&lt;"
        case ">": result += "&gt;"
        case "\"": result += "&quot;"
        case "'": result += "&#39;"
        default: result.append(character)
        }
        index += 1
    }
    return result
}

let defaultCSS = """
:root { color-scheme: light dark; }
body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    line-height: 1.6;
    max-width: 740px;
    margin: 2rem auto;
    padding: 0 1rem;
    color: #1d1d1f;
    background: #ffffff;
    /* A long address in the text breaks only where the line would not fit. */
    overflow-wrap: break-word;
}
h1, h2, h3, h4, h5, h6 { line-height: 1.25; margin-top: 1.6em; margin-bottom: 0.6em; }
p { margin: 0.8em 0; }
a { color: #0066cc; text-decoration: none; }
a:hover { text-decoration: underline; }
code {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    background: rgba(127, 127, 127, 0.12);
    padding: 0.1em 0.35em;
    border-radius: 3px;
    font-size: 0.95em;
}
pre {
    background: #f6f8fa;
    padding: 1em;
    border-radius: 6px;
    overflow-x: auto;
    direction: ltr;
}
pre code { background: transparent; padding: 0; border-radius: 0; }
pre.front-matter { color: #57606a; font-size: 0.85em; }
.hl-keyword { color: #b02275; }
.hl-string { color: #247438; }
.hl-number { color: #b55c12; }
.hl-comment { color: #757575; font-style: italic; }
.hl-type { color: #0f6e85; }
.hl-attribute { color: #693cab; }
.hashtag { color: #0a7e8c; font-weight: 500; }
blockquote {
    margin: 1em 0;
    padding: 0.4em 1em;
    border-inline-start: 4px solid #d0d7de;
    color: #57606a;
}
blockquote.alert { padding: 0.6em 1em; border-start-end-radius: 4px; border-end-end-radius: 4px; }
blockquote.alert > :first-child { margin-top: 0; }
blockquote.alert > :last-child { margin-bottom: 0; }
blockquote.alert::before { display: block; font-weight: 600; margin-bottom: 0.4em; }
blockquote.alert-note { border-inline-start-color: #0969da; background: rgba(9, 105, 218, 0.08); }
blockquote.alert-note::before { content: "Note"; color: #0969da; }
blockquote.alert-tip { border-inline-start-color: #1a7f37; background: rgba(26, 127, 55, 0.08); }
blockquote.alert-tip::before { content: "Tip"; color: #1a7f37; }
blockquote.alert-important { border-inline-start-color: #8250df; background: rgba(130, 80, 223, 0.08); }
blockquote.alert-important::before { content: "Important"; color: #8250df; }
blockquote.alert-warning { border-inline-start-color: #bf8700; background: rgba(191, 135, 0, 0.08); }
blockquote.alert-warning::before { content: "Warning"; color: #bf8700; }
blockquote.alert-caution { border-inline-start-color: #cf222e; background: rgba(207, 34, 46, 0.08); }
blockquote.alert-caution::before { content: "Caution"; color: #cf222e; }
dl { margin: 1em 0; }
dt { font-weight: 600; margin-top: 0.8em; }
dd { margin: 0.2em 0; margin-inline-start: 1.6em; color: #57606a; }
table { border-collapse: collapse; margin: 1em 0; }
table[dir="rtl"] { margin-left: auto; }
.table-scroll { margin: 1em 0; }
.table-scroll > table { margin-block: 0; }
th, td { border: 1px solid #d0d7de; padding: 0.4em 0.8em; text-align: start; }
th { background: #f6f8fa; }
tbody tr:nth-child(even) td { background: #f6f8fa; }
hr { border: none; border-top: 1px solid #d0d7de; margin: 2em 0; }
ul.task-list { list-style: none; padding-inline-start: 1.2em; }
/* Browsers draw a check box that cannot be clicked in a faint gray, which paper
   does not show. */
li input[type="checkbox"] {
    appearance: none; -webkit-appearance: none;
    display: inline-block; box-sizing: border-box;
    font: inherit; width: 0.85em; height: 0.85em;
    margin: 0; margin-inline-end: 0.45em;
    vertical-align: -0.08em;
    border: 1px solid #7a828b; border-radius: 0.2em;
    background: transparent;
}
li input[type="checkbox"]:checked { border-color: #0066cc; background: #0066cc; }
li input[type="checkbox"]:checked::before {
    content: ""; display: block; box-sizing: border-box;
    width: 0.3em; height: 0.55em;
    margin: 0.05em auto 0;
    border: solid #ffffff; border-width: 0 0.12em 0.12em 0;
    transform: rotate(45deg);
}
img { max-width: 100%; }
mark { background: #fff3a3; padding: 0 0.15em; }
.math.math-block { padding: 0.6em 1em; background: rgba(127,127,127,0.08); border-radius: 4px; font-family: ui-monospace, monospace; }
.math.math-inline { font-family: ui-monospace, monospace; }
.math { direction: ltr; }
.table-scroll, .math.math-block { overflow-x: auto; }
\(MarkdownHTMLExporter.mathCSS)
pre.mermaid { background: none; padding: 0; text-align: center; overflow-x: auto; }
.mermaid-svg { text-align: center; overflow-x: auto; }
.math.math-block, .mermaid-svg { margin: 1em 0; }
.footnotes { margin-top: 3em; border-top: 1px solid #d0d7de; padding-top: 1em; font-size: 0.92em; }
.footnote-backref { text-decoration: none; margin-inline-start: 0.25em; }
@media (prefers-color-scheme: dark) {
    body { color: #e6e6e6; background: #1c1c1e; }
    a { color: #4d9ff0; }
    \(MarkdownHTMLExporter.diagramOnDarkCSS)
    pre { background: #2a2a2d; }
    pre.front-matter { color: #a0a0a5; }
    blockquote { color: #a0a0a5; border-inline-start-color: #3a3a3d; }
    dd { color: #a0a0a5; }
    blockquote.alert-note { border-inline-start-color: #4c9df0; }
    blockquote.alert-note::before { color: #4c9df0; }
    blockquote.alert-tip { border-inline-start-color: #43c06a; }
    blockquote.alert-tip::before { color: #43c06a; }
    blockquote.alert-important { border-inline-start-color: #a98bfa; }
    blockquote.alert-important::before { color: #a98bfa; }
    blockquote.alert-warning { border-inline-start-color: #e3b341; }
    blockquote.alert-warning::before { color: #e3b341; }
    blockquote.alert-caution { border-inline-start-color: #f26d6d; }
    blockquote.alert-caution::before { color: #f26d6d; }
    th { background: #2a2a2d; }
    tbody tr:nth-child(even) td { background: #2a2a2d; }
    th, td { border-color: #3a3a3d; }
    li input[type="checkbox"] { border-color: #8e8e93; }
    li input[type="checkbox"]:checked { border-color: #2f7fd8; background: #2f7fd8; }
    .hl-keyword { color: #ff7dbb; }
    .hl-string { color: #77d187; }
    .hl-number { color: #f6a852; }
    .hl-comment { color: #a3a3a3; }
    .hl-type { color: #60c3d1; }
    .hl-attribute { color: #b895f0; }
    .hashtag { color: #5fc9d6; }
}
@media print {
    /* Print/PDF (both render this HTML in WebKit). Use the full page width
       instead of the centered screen column, force paper-light colors so a
       dark-mode export doesn't print a dark background, and keep block
       constructs from splitting across page boundaries. Last in the sheet so it
       wins over the dark-mode block above when paginating. */
    @page { margin: 0.75in; }
    /* WebKit's print pipeline drops every element's background color/image by
       default (matching a browser's "print backgrounds" setting being off),
       so a code block's panel, a table header's shading, an alert callout's
       tint, and highlighted text all silently lose their fill in the exported
       PDF/PNG — visible as syntax-colored text with no surrounding box. Opt
       every element back in; this must be `*`, not just `body`, because the
       property is not inherited. */
    * { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    body { max-width: none; margin: 0; padding: 0; color: #1d1d1f; background: #fff; }
    /* Paper has no horizontal scroll, so a code line wider than the page would
       clip and silently drop content. Wrap instead — preserving indentation via
       pre-wrap and breaking over-long unbroken tokens. (On screen the export
       keeps pre's overflow-x scroll, which reads better in a browser.) */
    pre, pre code { white-space: pre-wrap; overflow-wrap: anywhere; }
    .table-scroll, .math.math-block, pre.mermaid, .mermaid-svg { overflow: visible; }
    pre, blockquote, table, figure, img, tr, li,
    .math.math-block, pre.mermaid, .mermaid-svg { break-inside: avoid; page-break-inside: avoid; }
    h1, h2, h3, h4, h5, h6 { break-after: avoid; page-break-after: avoid; }
    p { orphans: 3; widows: 3; }
}
"""

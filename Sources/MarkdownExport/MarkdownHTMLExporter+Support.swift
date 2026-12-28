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

/// The proportions are those of the page in the editor (`MarkdownPageMetrics`), as parts of the
/// text size: 12 points between paragraphs at a body size of 17 are 0.7 em. A change there
/// belongs here too.
let defaultCSS = """
:root {
    color-scheme: light dark;
    /* An iPhone makes the text of wide lines larger, on paper and on its side. */
    -webkit-text-size-adjust: 100%;
    text-size-adjust: 100%;
}
body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Helvetica, Arial, sans-serif;
    line-height: 1.5;
    max-width: 42em;
    margin: 2rem auto;
    padding: 0 1rem;
    color: #1d1d1f;
    background: #ffffff;
    /* A long address in the text breaks only where the line would not fit. */
    overflow-wrap: break-word;
}
h1, h2, h3, h4, h5, h6 { line-height: 1.25; }
h1 { font-size: 1.88em; margin: 1.06em 0 0.25em; }
h2 { font-size: 1.53em; margin: 1.23em 0 0.31em; }
h3 { font-size: 1.24em; margin: 1.33em 0 0.29em; }
h4 { font-size: 1.06em; margin: 1.22em 0 0.33em; }
h5 { font-size: 0.94em; margin: 1.25em 0 0.38em; }
h6 { font-size: 0.82em; margin: 1.43em 0 0.43em; }
h1 + h2, h2 + h3, h3 + h4, h4 + h5, h5 + h6 { margin-top: 0.6em; }
body > :first-child { margin-top: 0; }
p { margin: 0 0 0.7em; }
a { color: #0066cc; text-decoration: none; }
a:hover { text-decoration: underline; }
code {
    font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace;
    background: rgba(0, 0, 0, 0.07);
    padding: 0.1em 0.35em;
    border-radius: 4px;
    font-size: 0.91em;
}
pre {
    background: #f5f5f5;
    margin: 0.94em 0;
    padding: 0.65em 0.94em;
    border-radius: 8px;
    overflow-x: auto;
    direction: ltr;
}
pre code { background: transparent; padding: 0; border-radius: 0; }
pre.front-matter { color: #66666c; font-size: 0.85em; }
.hl-keyword { color: #b02275; }
.hl-string { color: #247438; }
.hl-number { color: #b55c12; }
.hl-comment { color: #6b6b6b; font-style: italic; }
.hl-type { color: #0f6e85; }
.hl-attribute { color: #693cab; }
.hashtag { color: #0a7e8c; font-weight: 500; }
/* Text of every kind of list starts at the same distance. Markers stand to its left. */
ul, ol { margin: 0 0 0.7em; padding-inline-start: 2.6em; }
li ul, li ol { margin: 0.24em 0 0; padding-inline-start: 1.65em; }
li + li { margin-top: 0.24em; }
li::marker { color: #66666c; }
/* The marker needs a line of its own above something that can scroll. */
li:has(> pre:first-child, > .table-scroll:first-child, > .math-block:first-child, > .mermaid-svg:first-child)::before {
    content: "\\200b";
}
li > pre:first-child { margin-top: 0.24em; }
ul.task-list { list-style: none; }
ul.task-list > li > input, ul.task-list > li > p:first-child > input { margin-inline-start: -1.3em; }
blockquote {
    margin: 0.94em 0;
    padding: 0;
    padding-inline-start: 0.76em;
    border-inline-start: 3px solid #b3b3b6;
}
blockquote > :first-child { margin-top: 0; }
blockquote > :last-child { margin-bottom: 0; }
blockquote.alert { padding: 0.7em 0.76em; border-start-end-radius: 6px; border-end-end-radius: 6px; }
blockquote.alert > :first-child { margin-top: 0; }
blockquote.alert::before { display: block; font-weight: 600; margin-bottom: 0.24em; }
blockquote.alert-note { border-inline-start-color: #2f6fb5; background: rgba(47, 111, 181, 0.1); }
blockquote.alert-note::before { content: "Note"; color: #2263a8; }
blockquote.alert-tip { border-inline-start-color: #2e8b52; background: rgba(46, 139, 82, 0.1); }
blockquote.alert-tip::before { content: "Tip"; color: #02713a; }
blockquote.alert-important { border-inline-start-color: #7c4dd0; background: rgba(124, 77, 208, 0.1); }
blockquote.alert-important::before { content: "Important"; color: #7545c8; }
blockquote.alert-warning { border-inline-start-color: #b8860b; background: rgba(184, 134, 11, 0.1); }
blockquote.alert-warning::before { content: "Warning"; color: #805c04; }
blockquote.alert-caution { border-inline-start-color: #c0392b; background: rgba(192, 57, 43, 0.1); }
blockquote.alert-caution::before { content: "Caution"; color: #b62e21; }
details { margin: 0 0 0.7em; }
details > :last-child { margin-bottom: 0; }
summary { font-weight: 600; }
summary + * { margin-top: 0.7em; }
dl { margin: 0 0 0.7em; }
dt { font-weight: 600; }
dd + dt { margin-top: 0.7em; }
dd { margin: 0.24em 0 0; margin-inline-start: 1.65em; }
table { border-collapse: collapse; margin: 0.94em 0; }
table[dir="rtl"] { margin-left: auto; }
.table-scroll { margin: 0.94em 0; }
.table-scroll > table { margin-block: 0; }
th, td { border: 1px solid #d0d7de; padding: 0.4em 0.8em; text-align: start; }
th { background: #f5f5f5; }
tbody tr:nth-child(even) td { background: #f9f9f9; }
hr { border: none; border-top: 1px solid #c2c2c4; margin: 1.4em 0; }
/* Browsers draw a check box that cannot be clicked in a faint gray, which paper
   does not show. */
li input[type="checkbox"] {
    appearance: none; -webkit-appearance: none;
    display: inline-block; box-sizing: border-box;
    font: inherit; width: 0.85em; height: 0.85em;
    margin: 0; margin-inline-end: 0.2em; /* A space follows. */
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
.math.math-block { font-family: ui-monospace, monospace; }
/* A formula that is typeset in the browser gets a distance of its own there. */
.math-block mjx-container[display="true"] { margin: 0 !important; }
.math.math-inline { font-family: ui-monospace, monospace; }
.math { direction: ltr; }
.table-scroll, .math.math-block { overflow-x: auto; }
\(MarkdownHTMLExporter.mathCSS)
pre.mermaid { background: none; padding: 0; text-align: center; overflow-x: auto; }
.mermaid-svg { text-align: center; overflow-x: auto; }
.math.math-block, .mermaid-svg { margin: 0.94em 0; }
/* The notes 1 and 2 of one word would read as 12. */
sup[id^="fnref:"] + sup[id^="fnref:"] { margin-inline-start: 0.3em; }
.footnotes { margin-top: 3em; border-top: 1px solid #c2c2c4; padding-top: 1em; font-size: 0.92em; }
.footnote-backref { text-decoration: none; margin-inline-start: 0.25em; }
@media (prefers-color-scheme: dark) {
    body { color: #e6e6e6; background: #1c1c1e; }
    a { color: #4d9ff0; }
    \(MarkdownHTMLExporter.diagramOnDarkCSS)
    code { background: rgba(255, 255, 255, 0.13); }
    pre { background: #2c2c2e; }
    pre code { background: transparent; }
    pre.front-matter, li::marker { color: #a5a5ab; }
    blockquote { border-inline-start-color: #616164; }
    blockquote.alert-note { border-inline-start-color: #4c9df0; background: rgba(76, 157, 240, 0.1); }
    blockquote.alert-note::before { color: #4c9df0; }
    blockquote.alert-tip { border-inline-start-color: #43c06a; background: rgba(67, 192, 106, 0.1); }
    blockquote.alert-tip::before { color: #43c06a; }
    blockquote.alert-important { border-inline-start-color: #a98bfa; background: rgba(169, 139, 250, 0.1); }
    blockquote.alert-important::before { color: #a98bfa; }
    blockquote.alert-warning { border-inline-start-color: #e3b341; background: rgba(227, 179, 65, 0.1); }
    blockquote.alert-warning::before { color: #e3b341; }
    blockquote.alert-caution { border-inline-start-color: #f26d6d; background: rgba(242, 109, 109, 0.1); }
    blockquote.alert-caution::before { color: #f26d6d; }
    th { background: #2c2c2e; }
    tbody tr:nth-child(even) td { background: #242426; }
    th, td { border-color: #3a3a3d; }
    hr, .footnotes { border-top-color: #525255; }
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

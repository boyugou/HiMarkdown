import Foundation
import MarkdownCore

// MARK: - Security sanitization

//
// Exported HTML is rendered by the app's own WebKit (PNG/PDF/print) and shared
// as files, so a `javascript:` link or an `onerror` handler from an untrusted
// `.md` would execute. Sanitize at the single emit site, never in the parser
// (source fidelity: the raw `.md` is unchanged). Fail closed.

private let dangerousSchemes: Set<String> = ["javascript", "vbscript"]
// Raster image media types only. `image/svg+xml` is deliberately excluded: an
// SVG payload can carry `<script>`/`onload`, and a `data:image/svg+xml` value
// in an `<a href>` executes that script on top-level navigation when clicked.
private let safeDataPrefixes = [
    "image/png", "image/jpeg", "image/jpg", "image/gif", "image/webp", "image/bmp"
]

/// A URL safe to emit in `href`/`src`, or `"#"` when its scheme is dangerous.
/// Blocks `javascript:` / `vbscript:` and non-image `data:` URLs. The decision
/// mirrors how a browser normalizes a URL before dispatching its scheme — HTML
/// entities decoded, tab/CR/LF removed, leading controls/spaces stripped — so
/// `JaVaScRiPt:`, `&#106;avascript:`, and `\tjavascript:` are all caught. Safe
/// URLs are returned verbatim (the caller still HTML-escapes them).
public func sanitizeURL(_ url: String) -> String {
    let normalized = normalizedSchemeView(url)
    guard let colon = normalized.firstIndex(of: ":") else {
        return url // no scheme -> relative/anchor URL, safe
    }
    // A "scheme" is only a scheme if everything before the colon is scheme-legal
    // (letters/digits/+/-/.) and starts with a letter; otherwise the colon
    // belongs to a path (e.g. a Windows path or a fragment) and the URL is safe.
    let scheme = String(normalized[normalized.startIndex..<colon])
    guard isSchemeName(scheme) else { return url }

    if dangerousSchemes.contains(scheme) { return "#" }
    if scheme == "data" {
        let rest = normalized[normalized.index(after: colon)...]
        return safeDataPrefixes.contains(where: { rest.hasPrefix($0) }) ? url : "#"
    }
    return url
}

/// Whether a `sanitizeURL`-cleaned URL is a safe external link worth turning
/// into a clickable hyperlink field (RTF `HYPERLINK`, DOCX `w:hyperlink`): a
/// scheme of http/https/mailto/ftp/tel only. `sanitizeURL` already maps the
/// dangerous schemes (`javascript:`, non-image `data:`) to `#`, which fails the
/// `url != "#"` guard here, so a hostile URL never reaches a live link field.
public func isSafeExternalLinkScheme(_ url: String) -> Bool {
    guard url != "#", let colon = url.firstIndex(of: ":") else { return false }
    let scheme = url[url.startIndex..<colon].lowercased()
    return ["http", "https", "mailto", "ftp", "tel"].contains(scheme)
}

private func isSchemeName(_ scheme: String) -> Bool {
    guard let first = scheme.unicodeScalars.first, first.properties.isAlphabetic else { return false }
    return scheme.unicodeScalars.allSatisfy {
        $0.properties.isAlphabetic || ("0"..."9").contains(Character($0)) || $0 == "+" || $0 == "-" || $0 == "."
    }
}

/// Lowercased URL with HTML entities decoded, tab/CR/LF removed (the URL spec
/// strips these everywhere), and leading C0 controls / spaces dropped — the form
/// a browser's scheme check sees. Used only to decide safe/unsafe.
private func normalizedSchemeView(_ url: String) -> String {
    var decoded = decodeHTMLASCIIReferences(url)
    decoded.removeAll { $0 == "\t" || $0 == "\n" || $0 == "\r" }
    while let f = decoded.unicodeScalars.first, f.value < 0x20 || f.value == 0x7F || f == " " {
        decoded.removeFirst()
    }
    return decoded.lowercased()
}

/// Decode numeric references and the named ASCII separators needed to compare
/// authored HTML attributes with a scheme or anchor. The emitted HTML is unchanged.
func decodeHTMLASCIIReferences(_ string: String) -> String {
    guard string.contains("&") else { return string }
    var result = ""
    let scalars = Array(string.unicodeScalars)
    var i = 0
    while i < scalars.count {
        if scalars[i] == "&" {
            if let (scalar, length) = numericEntity(scalars, at: i) {
                result.unicodeScalars.append(scalar)
                i += length
                continue
            }
            if let (scalar, length) = namedEntityForSchemeCheck(scalars, at: i) {
                result.unicodeScalars.append(scalar)
                i += length
                continue
            }
        }
        result.unicodeScalars.append(scalars[i])
        i += 1
    }
    return result
}

private func numericEntity(_ scalars: [Unicode.Scalar], at start: Int) -> (Unicode.Scalar, Int)? {
    var i = start + 1
    guard i < scalars.count, scalars[i] == "#" else { return nil }
    i += 1
    let hex = i < scalars.count && (scalars[i] == "x" || scalars[i] == "X")
    if hex { i += 1 }
    let digitsStart = i
    while i < scalars.count {
        let value = scalars[i].value
        guard (48...57).contains(value) || (hex && ((65...70).contains(value) || (97...102).contains(value)))
        else { break }
        i += 1
    }
    guard i > digitsStart else { return nil }
    let digits = String(String.UnicodeScalarView(scalars[digitsStart..<i]))
    guard let value = UInt32(digits, radix: hex ? 16 : 10), let scalar = Unicode.Scalar(value) else { return nil }
    if i < scalars.count, scalars[i] == ";" { i += 1 }
    return (scalar, i - start)
}

/// Sanitizes a raw HTML block before emission. The block parser validates only
/// the block's *opening* line against the allow-list and then absorbs every
/// following non-blank line verbatim, so the body can contain arbitrary tags
/// (`<script>`, `<iframe>`, `<form>`, ...). This is where the whole block is
/// re-validated on the way out:
///
/// 1. Every tag whose element name is not on the emission allow-list is escaped
///    to `&lt;...&gt;` so it renders as literal text rather than active markup —
///    the contract in `docs/spec/images-and-raw-html.md` ("non-allow-listed
///    tags are escaped"). This is the load-bearing security step: the export
///    HTML is loaded into a JavaScript-enabled `WKWebView` for PDF/PNG/print,
///    so an un-escaped `<script>` would execute at export time (and in the
///    shared `.html` file).
/// 2. Dangerous attributes are stripped from the surviving allow-listed tags:
///    event handlers (`on*`), `style` (CSS injection / spoofing overlays). Only
///    a request for a page break survives, rewritten by `pageBreakAttribute`.
/// 3. URL-bearing attributes are clamped to safe URL schemes via `sanitizeURL`.
func sanitizeRawHTMLBlock(_ html: String) -> String {
    var result = escapingDisallowedTags(in: html)
    // Deny-by-default attribute pass: on each surviving allow-listed tag, keep
    // only known-safe attribute names and drop everything else. This closes the
    // class of deny-list leaks (a dangerous attribute nobody enumerated). The
    // explicit deny strippers below remain as a defense-in-depth backstop, so a
    // tokenizer bug here can only over-strip (benign), never re-admit a handler.
    result = keepingOnlyAllowedAttributes(in: result)
    result = removingAttributes(matching: "on[a-zA-Z]+", in: result)
    result = removingAttributes(matching: foreignStyleAttributePattern, in: result)
    // `ping` (on click) and the obsolete `background` (auto-loaded on render for
    // table/body elements) both fetch an arbitrary URL, letting an untrusted
    // `.md` track or exfiltrate to whoever opens the shared HTML. Neither is ever
    // produced from Markdown, so strip them like the event handlers rather than
    // URL-clamp them — even an https fetch is the privacy leak. (The remaining
    // URL attributes below — href/src/poster/srcset — are legitimate and are
    // clamped to safe schemes instead.)
    result = removingAttributes(matching: "ping", in: result)
    result = removingAttributes(matching: "background", in: result)
    result = sanitizingURLAttributes(in: result)
    return result
}

/// Sanitizes an `<svg>` fragment before it is spliced verbatim into export HTML.
/// A MathJax SVG is built from user LaTeX (`\href`, `\style`, `\cssId`, …), so it
/// is untrusted markup that the export WebView renders live and the shared `.html`
/// reloads. This applies `sanitizeRawHTMLBlock`'s emit-site contract to the SVG
/// namespace: clamp `href` / `xlink:href` to safe URL schemes, strip event
/// handlers (`on*`) and `style`, and remove `<script>` / `<foreignObject>` — the
/// SVG escape hatches into scriptable and arbitrary-HTML content — outright.
public func sanitizeInlineSVG(_ svg: String) -> String {
    var result = removingElements(named: ["script", "foreignObject"], in: svg)
    result = removingAttributes(matching: "on[a-zA-Z]+", in: result)
    result = removingAttributes(matching: "style", in: result)
    // `sanitizingURLAttributes` matches `\bhref`, so a namespaced `xlink:href`
    // is clamped while its `xlink:` prefix is preserved.
    result = sanitizingURLAttributes(in: result)
    return result
}

/// Removes each named element and its content case-insensitively (the paired
/// `<name …>…</name>` form, then any orphan open tag left without a closer),
/// spanning newlines. Used to strip the SVG scripting escape hatches before
/// inlining; quote-aware via `htmlTagBodyPattern` so an attribute value holding a
/// `>` does not truncate the open tag.
private func removingElements(named names: [String], in html: String) -> String {
    var result = html
    let options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]
    for name in names {
        for pattern in ["<\(name)\\b\(htmlTagBodyPattern)>.*?</\(name)\\s*>",
                        "<\(name)\\b\(htmlTagBodyPattern)>"] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { continue }
            let full = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: full, withTemplate: "")
        }
    }
    return result
}

/// Element names emitted verbatim from a raw HTML block: the block-level
/// allow-list the parser opens blocks with, plus inline formatting tags that
/// can legitimately appear inside a block (the ones the editor styles, plus
/// common typographic elements). Anything else — `script`, `style`, `iframe`,
/// `form`, `input`, `object`, `embed`, `svg`, ... — is escaped by
/// `escapingDisallowedTags`.
let htmlEmissionSafeTags: Set<String> = MarkdownParser.htmlBlockTags.union([
    "a", "b", "strong", "i", "em", "u", "s", "del", "ins", "mark", "small",
    "sub", "sup", "code", "samp", "kbd", "var", "cite", "q", "abbr", "dfn",
    "time", "span", "wbr", "br", "bdi", "bdo", "ruby", "rt", "rp", "data"
])

/// The body of a tag between its element name and the closing `>`: any run of
/// non-`>` characters where quoted attribute values may carry a literal `>`
/// (`title="a>b"`). Without the quote awareness a tokenizer stops at the first
/// `>` and splits a legitimate allow-listed tag in half — fail-closed (the
/// tail over-strips) but visibly corrupting.
let htmlTagBodyPattern = "(?:[^>\"']|\"[^\"]*\"|'[^']*')*"

/// Escapes the angle brackets of every HTML tag whose element name is not on
/// `htmlEmissionSafeTags`, leaving allow-listed tags untouched. Replacing
/// back-to-front keeps earlier match ranges valid. The body pattern spans
/// newlines, so a tag whose attributes wrap across lines is matched and
/// escaped as a unit.
private func escapingDisallowedTags(in html: String) -> String {
    let pattern = "</?([a-zA-Z][a-zA-Z0-9-]*)\\b\(htmlTagBodyPattern)>"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return html }
    let ns = NSMutableString(string: html)
    let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
    for match in matches.reversed() {
        let name = ns.substring(with: match.range(at: 1)).lowercased()
        guard !htmlEmissionSafeTags.contains(name) else { continue }
        let token = ns.substring(with: match.range)
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        ns.replaceCharacters(in: match.range, with: token)
    }
    return escapingUnterminatedDisallowedTagPrefix(in: ns as String)
}

private func escapingUnterminatedDisallowedTagPrefix(in html: String) -> String {
    // The trailing `(?:"[^"]*|'[^']*)?` accepts an UNTERMINATED quote at the
    // end of input, so `<script src="x` (no closing quote, no `>`) is still
    // recognized as a tag prefix and escaped.
    let pattern = "<(/?)([a-zA-Z][a-zA-Z0-9-]*)\\b\(htmlTagBodyPattern)(?:\"[^\"]*|'[^']*)?$"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return html }
    let ns = NSMutableString(string: html)
    let full = NSRange(location: 0, length: ns.length)
    guard let match = regex.firstMatch(in: html, range: full) else { return html }
    let name = ns.substring(with: match.range(at: 2)).lowercased()
    guard !htmlEmissionSafeTags.contains(name) else { return html }
    let token = ns.substring(with: match.range)
        .replacingOccurrences(of: "<", with: "&lt;")
    ns.replaceCharacters(in: match.range, with: token)
    return ns as String
}

private func removingAttributes(matching name: String, in html: String) -> String {
    // An attribute is preceded by a boundary the HTML tokenizer recognizes:
    // whitespace, `/` (after the tag name or between attributes), OR the closing
    // quote of the previous attribute's value. So `<p/onmouseover=…>` and
    // `<p title="x"onmouseover=…>` are both real handlers. Use a lookbehind for
    // the boundary so it is not consumed (consuming a `/` or the previous
    // attribute's closing quote would corrupt the tag), and exclude quotes from
    // the unquoted-value class so a stripped handler never eats the following
    // attribute's opening quote.
    let pattern = "(?<=[\\s/\"'])\(name)\\s*=\\s*(?:\"[^\"]*\"|'[^']*'|[^\\s>\"']+)"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return html }
    let full = NSRange(html.startIndex..., in: html)
    return regex.stringByReplacingMatches(in: html, range: full, withTemplate: "")
}

/// Re-emits URL-bearing attributes through `sanitizeURL`, preserving the quote
/// style. `srcset` is a candidate list, so each URL candidate is sanitized
/// independently. Replacing back-to-front keeps earlier match ranges valid.
private func sanitizingURLAttributes(in html: String) -> String {
    let pattern = "\\b(href|src|poster|srcset)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)'|([^\\s\"'>]+))"
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return html }
    let ns = NSMutableString(string: html)
    let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
    for match in matches.reversed() {
        let name = ns.substring(with: match.range(at: 1))
        let (valueRange, quote): (NSRange, String) =
            match.range(at: 2).location != NSNotFound
                ? (match.range(at: 2), "\"")
                : match.range(at: 3).location != NSNotFound
                    ? (match.range(at: 3), "'")
                    : (match.range(at: 4), "")
        guard valueRange.location != NSNotFound else { continue }
        let raw = ns.substring(with: valueRange)
        let safe = escapeAttribute(
            name.caseInsensitiveCompare("srcset") == .orderedSame
                ? sanitizeSrcset(raw)
                : sanitizeURL(raw)
        )
        let replacement = quote.isEmpty ? "\(name)=\"\(safe)\"" : "\(name)=\(quote)\(safe)\(quote)"
        ns.replaceCharacters(in: match.range, with: replacement)
    }
    return ns as String
}

private func sanitizeSrcset(_ value: String) -> String {
    value.split(separator: ",", omittingEmptySubsequences: false)
        .map { candidate in
            let leading = candidate.prefix { $0.isWhitespace }
            let trailing = candidate.reversed().prefix { $0.isWhitespace }.reversed()
            let trimmed = candidate.dropFirst(leading.count).dropLast(trailing.count)
            guard !trimmed.isEmpty else { return String(candidate) }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            let url = String(parts[0])
            let descriptor = parts.count > 1 ? " " + String(parts[1]) : ""
            return String(leading) + sanitizeURL(url) + descriptor + String(trailing)
        }
        .joined(separator: ",")
}

/// Named character references browsers resolve inside attribute values that are
/// relevant to scheme smuggling: `&colon;` (the scheme separator) and the
/// whitespace names `&Tab;` / `&NewLine;`, which a browser strips from the
/// scheme exactly like the numeric `&#9;` / `&#10;` forms already handled. The
/// decoded whitespace is then removed by `normalizedSchemeView`, so e.g.
/// `java&Tab;script:` normalizes to `javascript:` and is blocked. Matched
/// case-insensitively: that only ever makes the scheme check *more* permissive
/// (it never rewrites the emitted URL, only the string the scheme test sees).
private func namedEntityForSchemeCheck(_ scalars: [Unicode.Scalar], at start: Int) -> (Unicode.Scalar, Int)? {
    let table: [(String, Unicode.Scalar)] = [
        ("&colon;", ":"),
        ("&Tab;", "\t"),
        ("&NewLine;", "\n"),
    ]
    for (name, scalar) in table {
        let token = Array(name.unicodeScalars)
        guard start + token.count <= scalars.count else { continue }
        var matched = true
        for k in 0..<token.count where Character(scalars[start + k]).lowercased() != Character(token[k]).lowercased() {
            matched = false
            break
        }
        if matched { return (scalar, token.count) }
    }
    return nil
}

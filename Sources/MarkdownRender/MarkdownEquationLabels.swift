import Foundation
import PlatformKit
import MarkdownCore

/// Resolves LaTeX equation cross-references: a display-math block tagged with
/// `\label{key}` is numbered (1, 2, … in document order, matching the rendered
/// `(n)` equation labels), and an inline `$\ref{key}$` / `$\eqref{key}$`
/// resolves to that number. Follows amsmath cross-reference behavior.
public enum MarkdownEquationLabels {
    public struct Numbering: Equatable {
        public let byLabel: [String: Int]
        public let byBlockLocation: [Int: Int]
    }

    /// Map of `\label{…}` key → equation number, scanning `.mathBlock` bodies
    /// in document order. Equation numbers count every display-math block, so
    /// they line up with the `(n)` labels drawn next to rendered equations.
    public static func numbersByLabel(in document: ParsedMarkdown, source: String) -> [String: Int] {
        numbering(in: document.blocks, source: source).byLabel
    }

    /// Same as `numbersByLabel(in:source:)` but driven directly from a block
    /// list (the exporters hold blocks, not a `ParsedMarkdown`). Blocks are
    /// counted in source order so the numbering matches `numbersByBlockLocation`.
    public static func numbersByLabel(in blocks: [MarkdownBlock], source: String) -> [String: Int] {
        numbering(in: blocks, source: source).byLabel
    }

    /// Computes all display-math numbering indexes in a single source-ordered
    /// pass. Callers that need both maps should use this instead of calling
    /// `numbersByLabel` and `numbersByBlockLocation` separately; doing so avoids
    /// sorting and walking the same block list twice on export/render paths.
    /// Whether a display-math body provides its own number (a manual `\tag` baked
    /// into the image, or an auto-numbering `\begin{…}` environment) or opts out
    /// (`\nonumber`) — so the editor should not draw an extra overlay number.
    ///
    /// Only the amsmath environments that emit their own equation numbers count.
    /// Layout-only environments (`pmatrix`, `cases`, `aligned`, `array`, …) do
    /// not number themselves, so a `$$\begin{pmatrix}…$$` block still needs the
    /// overlay `(n)` — treating every `\begin{` as self-numbering dropped it.
    public static func bodySelfNumbers(_ body: String) -> Bool {
        body.contains("\\tag") || body.contains("\\nonumber") || containsNumberingEnvironment(body)
    }

    /// amsmath equation environments. Their unstarred form bakes its own
    /// number(s); the starred form (`align*`) explicitly suppresses numbering.
    /// Either way the editor must not add an overlay number, so both are treated
    /// as self-numbering — unlike layout-only environments (`pmatrix`, `cases`,
    /// `aligned`, `array`), which carry no number and keep the overlay.
    private static let numberingEnvironments: Set<String> = [
        "equation", "align", "alignat", "flalign", "gather", "multline", "eqnarray"
    ]

    /// True if `body` opens any amsmath equation environment in either its
    /// numbered or starred form. Layout-only environments do not match.
    private static func containsNumberingEnvironment(_ body: String) -> Bool {
        var cursor = body.startIndex
        let beginToken = "\\begin{"
        while let begin = body.range(of: beginToken, range: cursor..<body.endIndex) {
            guard let close = body.range(of: "}", range: begin.upperBound..<body.endIndex) else { break }
            var name = String(body[begin.upperBound..<close.lowerBound])
            if name.hasSuffix("*") { name.removeLast() }
            if numberingEnvironments.contains(name) { return true }
            cursor = close.upperBound
        }
        return false
    }

    public static func numbering(in blocks: [MarkdownBlock], source: String) -> Numbering {
        let ns = source as NSString
        var byLabel: [String: Int] = [:]
        var byBlockLocation: [Int: Int] = [:]
        var equationNumber = 0
        let mathBlocks = sourceOrderedMathBlocks(blocks)
        for block in mathBlocks {
            equationNumber += 1
            byBlockLocation[block.sourceRange.location] = equationNumber
            let range = block.contentRange
            guard range.location != NSNotFound, range.length > 0, NSMaxRange(range) <= ns.length else { continue }
            let body = ns.substring(with: range)
            for label in labels(in: body) {
                if byLabel[label] == nil { byLabel[label] = equationNumber }
            }
        }
        return Numbering(byLabel: byLabel, byBlockLocation: byBlockLocation)
    }

    /// If `latex` is exactly a reference command (`\ref{key}` or `\eqref{key}`,
    /// ignoring surrounding whitespace), returns the rendered replacement using
    /// `numbers`: `\ref` → "1", `\eqref` → "(1)". Returns nil otherwise so the
    /// caller renders the math literally.
    public static func resolvedReference(latex: String, numbers: [String: Int]) -> String? {
        resolvedReference(latex: latex, numbers: { numbers })
    }

    /// Closure overload: `numbers` is evaluated only when `latex` is actually a
    /// `\ref` / `\eqref` command, so callers can defer building the equation
    /// index until a reference is encountered. Non-reference math returns nil
    /// without touching the index.
    public static func resolvedReference(latex: String, numbers: () -> [String: Int]) -> String? {
        let trimmed = latex.trimmingCharacters(in: .whitespacesAndNewlines)
        for (command, wraps) in [("\\eqref", true), ("\\ref", false)] {
            guard trimmed.hasPrefix(command + "{"), trimmed.hasSuffix("}") else { continue }
            let keyStart = trimmed.index(trimmed.startIndex, offsetBy: command.count + 1)
            let key = String(trimmed[keyStart..<trimmed.index(before: trimmed.endIndex)])
            guard let number = numbers()[key] else { return nil }
            return wraps ? "(\(number))" : "\(number)"
        }
        return nil
    }

    /// Maps each display-math (`.mathBlock`) block's `sourceRange.location` to
    /// its 1-based equation number in document order, counting every display
    /// block so the numbers line up with the editor's `(n)` labels and with
    /// `numbersByLabel`. Used by the exporters to number equations consistently
    /// across the HTML emit and the offline SVG pre-render.
    public static func numbersByBlockLocation(in blocks: [MarkdownBlock]) -> [Int: Int] {
        numbering(in: blocks, source: "").byBlockLocation
    }

    /// Prepares a display-math body for export: strips `\label{…}` (cross-refs
    /// are resolved out of band) and appends `\tag{n}` so MathJax renders the
    /// `(n)` number the editor shows. A body that already self-numbers — an
    /// explicit `\tag`/`\nonumber`, or a numbering environment (align, gather, …)
    /// — is returned untagged, so the author's own custom tag is not overridden and a
    /// `\nonumber` is not forced to a number (this matches `bodySelfNumbers`, the
    /// exact condition the editor uses to suppress its overlay). Layout-only
    /// environments (`pmatrix`, `cases`, …) do NOT self-number, so they still get
    /// the `\tag` — the editor draws an overlay number for them, and `\tag` after
    /// such an environment renders correctly in MathJax.
    public static func exportBody(_ body: String, number: Int?) -> String {
        var stripped = body
        if let regex = MarkdownRegexCache.regex(#"\\label\{[^}]*\}"#) {
            let ns = stripped as NSString
            stripped = regex.stringByReplacingMatches(
                in: stripped,
                range: NSRange(location: 0, length: ns.length),
                withTemplate: ""
            )
        }
        guard let number, !bodySelfNumbers(stripped) else { return stripped }
        let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(trimmed) \\tag{\(number)}"
    }

    /// All `\label{…}` keys in a math body.
    private static func labels(in body: String) -> [String] {
        guard let regex = MarkdownRegexCache.regex(#"\\label\{([^}]+)\}"#) else { return [] }
        let ns = body as NSString
        return regex.matches(in: body, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 1))
        }
    }

    private static func sourceOrderedMathBlocks(_ blocks: [MarkdownBlock]) -> [MarkdownBlock] {
        let mathBlocks = blocks.filter { $0.kind == .mathBlock }
        guard mathBlocks.count > 1 else {
            return mathBlocks
        }
        for index in mathBlocks.indices.dropFirst() {
            if mathBlocks[index - 1].sourceRange.location > mathBlocks[index].sourceRange.location {
                return mathBlocks.sorted { $0.sourceRange.location < $1.sourceRange.location }
            }
        }
        return mathBlocks
    }
}

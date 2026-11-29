import Foundation
import MarkdownCore

/// The text the Quick Look thumbnail draws: a title and a few plain-text body
/// lines lifted from a Markdown source. Both are already stripped of Markdown
/// markup and truncated, so the thumbnail extension can hand them straight to a
/// text-drawing call.
public struct QuickLookThumbnailContent: Equatable {
    /// The document title — the first heading, or the first line of prose when
    /// there is no heading. Empty only when the document has no drawable text.
    public let title: String
    /// Plain-text body lines following the title, markup removed.
    public let bodyLines: [String]

    /// Extracts the title and up to `maxBodyLines` body lines from `source`.
    ///
    /// The title reuses `MarkdownDocumentTitleHeuristic` (first ATX/setext
    /// heading, front matter skipped); with no heading it falls back to the
    /// first non-blank prose line. Body lines are the subsequent non-blank
    /// content lines with leading block markers (`#`, `>`, list bullets, fence
    /// ticks) and inline emphasis/link markup removed, each clipped to
    /// `maxLineLength` characters.
    public static func content(
        from source: String,
        maxBodyLines: Int = 6,
        maxLineLength: Int = 90
    ) -> QuickLookThumbnailContent {
        let rawLines = source.components(separatedBy: "\n")
        let start = firstContentLineIndex(in: rawLines)

        let heuristicTitle = MarkdownDocumentTitleHeuristic.suggestedTitle(from: source)

        var title = heuristicTitle ?? ""
        var bodyStart = start
        var titleLineIndex: Int? = nil

        if title.isEmpty {
            // No heading: use the first non-blank line as the title.
            if let firstIndex = (start..<rawLines.count).first(where: { !isBlank(rawLines[$0]) }) {
                title = plainText(rawLines[firstIndex], maxLength: maxLineLength)
                titleLineIndex = firstIndex
                bodyStart = firstIndex + 1
            }
        } else {
            // Skip past the heading line the title came from so it is not also
            // repeated as the first body line.
            if let firstIndex = (start..<rawLines.count).first(where: { !isBlank(rawLines[$0]) }) {
                titleLineIndex = firstIndex
                bodyStart = firstIndex + 1
                // A setext heading occupies two lines (text + underline); skip
                // the underline too.
                if firstIndex + 1 < rawLines.count, isSetextUnderline(rawLines[firstIndex + 1]) {
                    bodyStart = firstIndex + 2
                }
            }
        }

        var bodyLines: [String] = []
        var index = bodyStart
        var inFence = false
        while index < rawLines.count, bodyLines.count < maxBodyLines {
            defer { index += 1 }
            let line = rawLines[index]
            if index == titleLineIndex { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if isFenceDelimiter(trimmed) {
                inFence.toggle()
                continue
            }
            if inFence {
                // Show code content verbatim (only whitespace-trimmed).
                if trimmed.isEmpty { continue }
                bodyLines.append(clip(trimmed, maxLength: maxLineLength))
                continue
            }
            if isBlank(line) { continue }
            if isThematicBreak(trimmed) || isTableSeparator(trimmed) { continue }
            let text = plainText(line, maxLength: maxLineLength)
            if text.isEmpty { continue }
            bodyLines.append(text)
        }

        return QuickLookThumbnailContent(title: title, bodyLines: bodyLines)
    }

    // MARK: - Line classification

    private static func isBlank(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func isFenceDelimiter(_ trimmed: String) -> Bool {
        trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        let stripped = trimmed.filter { $0 != " " }
        return stripped.allSatisfy { $0 == "-" } && stripped.count >= 3
            || stripped.allSatisfy { $0 == "*" } && stripped.count >= 3
            || stripped.allSatisfy { $0 == "_" } && stripped.count >= 3
    }

    private static func isTableSeparator(_ trimmed: String) -> Bool {
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        return trimmed.allSatisfy { $0 == "|" || $0 == "-" || $0 == ":" || $0 == " " }
    }

    private static func isSetextUnderline(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        return trimmed.allSatisfy { $0 == "=" } || trimmed.allSatisfy { $0 == "-" }
    }

    /// Index of the first line after any leading YAML (`---`) / TOML (`+++`)
    /// front-matter block, or 0 when there is none.
    private static func firstContentLineIndex(in lines: [String]) -> Int {
        guard let first = lines.first else { return 0 }
        let opener: String
        if first == "---" {
            opener = "---"
        } else if first == "+++" {
            opener = "+++"
        } else {
            return 0
        }
        var i = 1
        while i < lines.count {
            if MarkdownFrontMatter.closes(opener: opener, line: lines[i].trimmingCharacters(in: .whitespaces)) {
                return i + 1
            }
            i += 1
        }
        return 0
    }

    // MARK: - Markup stripping

    /// Removes leading block markers and inline emphasis/link markup from a
    /// single line, collapses whitespace, and clips to `maxLength`.
    private static func plainText(_ line: String, maxLength: Int) -> String {
        var s = Substring(line)
        // Leading indentation.
        s = s.drop(while: { $0 == " " || $0 == "\t" })
        // ATX heading markers.
        while s.first == "#" { s = s.dropFirst() }
        // Blockquote / list / quote markers, possibly repeated (`> - `).
        var changed = true
        while changed {
            changed = false
            let before = s
            s = s.drop(while: { $0 == " " })
            if let first = s.first, first == ">" || first == "-" || first == "*" || first == "+" {
                s = s.dropFirst()
                changed = true
            } else if let dotRange = orderedListMarkerRange(s) {
                s = s[dotRange...]
                changed = true
            }
            if s == before { changed = false }
        }
        s = s.drop(while: { $0 == " " })

        var text = String(s)
        // Inline code ticks and emphasis/strike/highlight delimiters.
        text = text.replacingOccurrences(of: "`", with: "")
        for delim in ["***", "___", "**", "__", "~~", "==", "*", "_"] {
            text = text.replacingOccurrences(of: delim, with: "")
        }
        text = collapseLinks(in: text)
        // Collapse internal whitespace.
        text = text.split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        text = text.trimmingCharacters(in: .whitespaces)
        return clip(text, maxLength: maxLength)
    }

    /// The index just past an ordered-list marker (`12. ` / `3) `) at the start
    /// of `s`, or nil when `s` does not begin with one.
    private static func orderedListMarkerRange(_ s: Substring) -> Substring.Index? {
        var idx = s.startIndex
        var sawDigit = false
        while idx < s.endIndex, s[idx].isNumber {
            sawDigit = true
            idx = s.index(after: idx)
        }
        guard sawDigit, idx < s.endIndex, s[idx] == "." || s[idx] == ")" else { return nil }
        return s.index(after: idx)
    }

    private static func clip(_ text: String, maxLength: Int) -> String {
        guard text.count > maxLength else { return text }
        return String(text.prefix(maxLength)).trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    /// `![alt](url)` / `[text](url)` → the alt/link text, dropping the URL.
    private static func collapseLinks(in text: String) -> String {
        var result = ""
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            let isImage = (c == "!" && text.index(after: i) < text.endIndex && text[text.index(after: i)] == "[")
            let bracketStart = isImage ? text.index(after: i) : i
            if c == "[" || isImage {
                if let bracketEnd = text[bracketStart...].firstIndex(of: "]"),
                   text.index(after: bracketEnd) < text.endIndex,
                   text[text.index(after: bracketEnd)] == "(",
                   let parenEnd = text[bracketEnd...].firstIndex(of: ")") {
                    result.append(String(text[text.index(after: bracketStart)..<bracketEnd]))
                    i = text.index(after: parenEnd)
                    continue
                }
            }
            result.append(c)
            i = text.index(after: i)
        }
        return result
    }
}

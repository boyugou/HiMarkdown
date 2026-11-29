import Foundation
import MarkdownCore

/// Extracts a human-meaningful title from a Markdown document's source text so
/// the Save panel can default to it instead of "Untitled" when the user has
/// already written a heading. The heuristic looks for the first heading in the
/// document — ATX (`# title`) or setext (`title\n===`) — skipping YAML / TOML
/// front matter, then strips inline Markdown markup and sanitizes the result
/// for use as a filename.
///
/// Returns `nil` if no heading is found or the extracted text is empty after
/// sanitization, so the caller can keep its existing fallback.
public enum MarkdownDocumentTitleHeuristic {
    /// Maximum characters in the derived filename; macOS itself allows much
    /// more, but a 60-char cap keeps Save-panel defaults readable.
    private static let maxLength = 60

    // `MarkdownDocument.displayedTitle` (the primary caller) is read several
    // times per keystroke — window title, sidebar tab, toolbar, and their
    // accessibility labels all pull from the same document snapshot — so
    // memoizing the single most recent (source, result) pair turns those
    // redundant whole-document scans into one. Lock-protected rather than
    // actor-isolated: this is a Foundation-only module shared by both the
    // macOS app and iOS Share-as-HTML/PDF, with no single UI-framework actor
    // to pin to.
    private static let memoLock = NSLock()
    nonisolated(unsafe) private static var memoizedSource: String?
    nonisolated(unsafe) private static var memoizedResult: String?

    public static func suggestedTitle(from source: String) -> String? {
        memoLock.lock()
        if memoizedSource == source {
            let result = memoizedResult
            memoLock.unlock()
            return result
        }
        memoLock.unlock()

        let result = computeSuggestedTitle(from: source)

        memoLock.lock()
        memoizedSource = source
        memoizedResult = result
        memoLock.unlock()

        return result
    }

    private static func computeSuggestedTitle(from source: String) -> String? {
        let lines = source.components(separatedBy: "\n")
        var index = skippedFrontMatterEnd(in: lines)

        while index < lines.count {
            let line = lines[index]

            if let atx = atxHeadingText(line) {
                return sanitize(atx)
            }

            if let setext = setextHeadingText(currentLine: line, nextLine: index + 1 < lines.count ? lines[index + 1] : nil) {
                return sanitize(setext)
            }

            index += 1
        }
        return nil
    }

    /// Strips opening `#` markers (1–6), trailing `#` runs, and surrounding
    /// whitespace. Allows the CommonMark up-to-three leading spaces. Returns
    /// `nil` if the line is not an ATX heading or has empty content.
    private static func atxHeadingText(_ line: String) -> String? {
        let trimmedLeading = dropLeadingSpaces(line, max: 3)
        var hashes = 0
        var rest = Substring(trimmedLeading)
        while let first = rest.first, first == "#", hashes < 6 {
            rest = rest.dropFirst()
            hashes += 1
        }
        guard hashes >= 1, hashes <= 6 else { return nil }
        // The hashes must be followed by a space or end-of-line.
        guard rest.first == " " || rest.isEmpty else { return nil }
        // Drop the separating space(s).
        let content = rest.drop(while: { $0 == " " })
        // Strip an optional trailing run of spaces+hashes (closing form).
        let stripped = content.reversed().drop(while: { $0 == " " || $0 == "#" })
        let result = String(stripped.reversed())
        return result.isEmpty ? nil : result
    }

    /// A setext heading is a non-empty content line followed by a line of all
    /// `=` (level 1) or `-` (level 2) characters. The underline may have
    /// trailing whitespace but nothing else.
    private static func setextHeadingText(currentLine: String, nextLine: String?) -> String? {
        guard let nextLine else { return nil }
        let content = currentLine.trimmingCharacters(in: .whitespaces)
        guard !content.isEmpty else { return nil }
        let underline = nextLine.trimmingCharacters(in: .whitespaces)
        guard !underline.isEmpty else { return nil }
        let isLevel1 = underline.allSatisfy { $0 == "=" }
        let isLevel2 = underline.allSatisfy { $0 == "-" }
        // A line of only hyphens is also a thematic break; treat it as setext
        // only when the preceding line has content, which we already checked.
        guard isLevel1 || isLevel2 else { return nil }
        return content
    }

    /// Walks past a YAML (`---`) or TOML (`+++`) front-matter block at the very
    /// top of the document. Returns the index of the first line after the
    /// closing fence, or 0 if there is no front matter.
    private static func skippedFrontMatterEnd(in lines: [String]) -> Int {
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
        return 0  // Unterminated front matter — treat as no front matter.
    }

    private static func dropLeadingSpaces(_ line: String, max limit: Int) -> String {
        var count = 0
        var index = line.startIndex
        while index < line.endIndex, line[index] == " ", count < limit {
            index = line.index(after: index)
            count += 1
        }
        return String(line[index...])
    }

    /// Strips inline Markdown formatting, removes characters illegal or
    /// awkward in filenames, collapses whitespace, and truncates to
    /// `maxLength` at a word boundary.
    private static func sanitize(_ text: String) -> String? {
        var s = text

        // Inline code spans: keep their contents (drop the backticks).
        s = s.replacingOccurrences(of: "`", with: "")

        // Emphasis / strong / strike runs: remove the delimiters but keep the
        // wrapped text. We strip the delimiter characters greedily, which is
        // intentionally loose — a filename does not need precise Markdown
        // parsing.
        for delim in ["***", "___", "**", "__", "~~", "==", "*", "_"] {
            s = s.replacingOccurrences(of: delim, with: "")
        }

        // Links and images: keep the link text, drop the URL.
        // `![alt](url)` → `alt`; `[text](url)` → `text`.
        s = collapseLinks(in: s)

        // Replace path-illegal characters with spaces so the result is safe to
        // use as a filename (macOS forbids `/` and `:` in HFS-displayed names).
        let illegal: Set<Character> = ["/", ":", "\\", "\u{0}"]
        s = String(s.map { illegal.contains($0) ? " " : $0 })

        // Trim leading/trailing whitespace and a leading dot (so the file does
        // not become hidden).
        s = s.trimmingCharacters(in: .whitespaces)
        while s.hasPrefix(".") { s.removeFirst() }
        s = s.trimmingCharacters(in: .whitespaces)

        // Collapse internal whitespace runs to a single space.
        s = s.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")

        guard !s.isEmpty else { return nil }

        // Truncate at a word boundary when over the limit.
        if s.count > maxLength {
            let cap = s.index(s.startIndex, offsetBy: maxLength)
            let head = String(s[..<cap])
            if let lastSpace = head.lastIndex(of: " ") {
                s = String(head[..<lastSpace])
            } else {
                s = head
            }
        }

        return s.isEmpty ? nil : s
    }

    /// `![alt](url "title")` → `alt`; `[text](url "title")` → `text`. Done with
    /// a simple state scan so we do not pull in the full parser for a filename.
    private static func collapseLinks(in text: String) -> String {
        var result = ""
        var i = text.startIndex
        while i < text.endIndex {
            let c = text[i]
            // Image: `![...](...)`
            if c == "!", text.index(after: i) < text.endIndex, text[text.index(after: i)] == "[" {
                let bracketStart = text.index(after: i)
                if let bracketEnd = text[bracketStart...].firstIndex(of: "]"),
                   text.index(after: bracketEnd) < text.endIndex,
                   text[text.index(after: bracketEnd)] == "(",
                   let parenEnd = text[bracketEnd...].firstIndex(of: ")") {
                    let inner = text[text.index(after: bracketStart)..<bracketEnd]
                    result.append(String(inner))
                    i = text.index(after: parenEnd)
                    continue
                }
            }
            // Link: `[...](...)`
            if c == "[" {
                if let bracketEnd = text[i...].firstIndex(of: "]"),
                   text.index(after: bracketEnd) < text.endIndex,
                   text[text.index(after: bracketEnd)] == "(",
                   let parenEnd = text[bracketEnd...].firstIndex(of: ")") {
                    let inner = text[text.index(after: i)..<bracketEnd]
                    result.append(String(inner))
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

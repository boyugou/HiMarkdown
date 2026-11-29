import Foundation
import MarkdownCore

/// Heading slugs, shared by in-editor anchor resolution
/// (`MarkdownHeadingAnchor`) and HTML/TOC export (`MarkdownHTMLExporter`) so a
/// `[text](#fragment)` link resolves to exactly the heading the exporter gives
/// that `id`. Keeping the rule in one place keeps the editor and exporter
/// slugs identical — including for a heading whose text contains a link or
/// image — so an in-app anchor click and the exported HTML link land on the
/// same heading.
public enum MarkdownHeadingSlug {
    /// Slug for a heading's display text (markup already stripped): lowercased,
    /// letters/digits kept, only spaces / hyphens / underscores become hyphens
    /// while other punctuation is dropped (so `What's New?` → `whats-new`, not
    /// `what-s-new`), consecutive hyphens collapsed, no leading/trailing hyphen.
    /// This matches the common heading-slug convention.
    public static func slug(for text: String) -> String {
        var result = ""
        for scalar in text.lowercased().unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) {
                result.unicodeScalars.append(scalar)
            } else if scalar == " " || scalar == "-" || scalar == "_" {
                result.append("-")
            }
            // Other punctuation is dropped (no hyphen).
        }
        while result.contains("--") {
            result = result.replacingOccurrences(of: "--", with: "-")
        }
        return result.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    /// The slug used as an `id` / anchor fragment: markup stripped first, and an
    /// empty result (a heading made only of punctuation) mapped to `section`.
    public static func anchorSlug(for headingText: String) -> String {
        let base = slug(for: strippedMarkup(headingText))
        return base.isEmpty ? "section" : base
    }

    /// The unique anchor slug for a heading given the slugs already claimed by
    /// earlier headings: the base slug, then `-1`, `-2`, … until one is free,
    /// recording the result in `assigned`. Uniqueness checks the FINAL assigned
    /// set (not a per-base counter), so a literal-numbered heading like
    /// `Setup 1` and an auto-suffixed duplicate of `Setup` cannot collide.
    ///
    /// Both in-editor anchor resolution (`MarkdownHeadingAnchor`) and HTML/EPUB
    /// export (`MarkdownHTMLExporter.assignHeadingSlugs`) iterate the heading
    /// blocks in document order through THIS function, so a `#fragment` link
    /// resolves in the editor to exactly the heading the exporter gives that id.
    public static func uniqueAnchorSlug(forHeadingText text: String, assigned: inout Set<String>) -> String {
        let base = anchorSlug(for: text)
        var slug = base
        var counter = 1
        while assigned.contains(slug) {
            slug = "\(base)-\(counter)"
            counter += 1
        }
        assigned.insert(slug)
        return slug
    }

    /// Drops link/image URLs from heading text so they don't pollute the slug:
    /// `[docs](url)` → `docs`, `![alt](src)` → `alt`, `[text][ref]` → `text`.
    /// A light pre-pass (no full parser); slug normalization absorbs any slack.
    public static func strippedMarkup(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let isImage = c == "!" && i + 1 < chars.count && chars[i + 1] == "["
            if c == "[" || isImage {
                let openIndex = isImage ? i + 1 : i
                var j = openIndex + 1
                var depth = 1
                while j < chars.count, depth > 0 {
                    if chars[j] == "\\" { j += 2; continue }
                    if chars[j] == "[" { depth += 1 } else if chars[j] == "]" { depth -= 1 }
                    j += 1
                }
                if depth == 0 {
                    result.append(contentsOf: chars[(openIndex + 1)..<(j - 1)])
                    if j < chars.count, chars[j] == "(" {
                        var k = j + 1
                        while k < chars.count, chars[k] != ")" {
                            if chars[k] == "\\" { k += 2; continue }
                            k += 1
                        }
                        i = (k < chars.count ? k + 1 : k)
                        continue
                    }
                    if j < chars.count, chars[j] == "[" {
                        var k = j + 1
                        while k < chars.count, chars[k] != "]" {
                            if chars[k] == "\\" { k += 2; continue }
                            k += 1
                        }
                        i = (k < chars.count ? k + 1 : k)
                        continue
                    }
                    i = j
                    continue
                }
            }
            result.append(c)
            i += 1
        }
        return result
    }
}

import Foundation
import PlatformKit
import MarkdownCore

/// Resolves the per-document image root directory declared by a `root-url` key
/// in the leading YAML/TOML front matter. With a root set, an absolute-rooted
/// image path (`![](/img/x.png)`) resolves *below that directory* rather than
/// against the filesystem root — the website-authoring convention where `/`
/// means the site root. Without front matter or the key, resolution is
/// unchanged (a `/`-path keeps its filesystem-root meaning).
///
/// Pure string/URL logic so the front-matter scan and path resolution are
/// unit-testable without the editor or disk.
public enum MarkdownImageRootURL {
    /// The image root directory for `source`, or nil when there is no
    /// front-matter `root-url` (or it is relative and no `documentBaseURL` is
    /// available to resolve it against). `documentBaseURL` is the document's own
    /// directory.
    public static func resolved(forSource source: String, documentBaseURL: URL?) -> URL? {
        guard let raw = frontMatterValue(forKey: "root-url", in: source), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("/") {
            return URL(fileURLWithPath: raw).standardizedFileURL
        }
        guard let documentBaseURL else { return nil }
        return documentBaseURL.appendingPathComponent(raw).standardizedFileURL
    }

    /// The file URL for an absolute-rooted image `destination` (`/a/b.png`)
    /// resolved below `rootURL`. Returns nil when there is no root or the
    /// destination is not absolute-rooted (so the caller keeps its default
    /// resolution).
    public static func imageURL(forRootedDestination destination: String, rootURL: URL?) -> URL? {
        guard let rootURL, destination.hasPrefix("/") else { return nil }
        let relative = String(destination.drop(while: { $0 == "/" }))
        guard !relative.isEmpty else { return nil }
        let resolved = rootURL.appendingPathComponent(relative).standardizedFileURL
        // The root is a confinement boundary (the website `/` convention), so a
        // `..`-laden destination must not escape it, and a symlink inside the
        // root must not point outside it. standardizedFileURL collapses `..` but
        // does NOT resolve symlinks, so compare symlink-resolved paths — and
        // canonicalize BOTH sides so a symlinked root prefix (e.g. macOS
        // /tmp -> /private/tmp) doesn't read as an escape.
        let rootCanonical = rootURL.resolvingSymlinksInPath().path
        let resolvedCanonical = resolved.resolvingSymlinksInPath().path
        // A `/` root (root-url: /) means the filesystem root, where the boundary
        // is just "/"; for any other root it is the root plus a separator (so
        // `/srv/site` does not admit `/srv/siteEvil`).
        let boundary = rootCanonical == "/" ? "/" : rootCanonical + "/"
        guard resolvedCanonical == rootCanonical || resolvedCanonical.hasPrefix(boundary) else {
            return nil
        }
        return resolved
    }

    /// Reads a top-level scalar `key: value` from the leading front-matter block
    /// (opened by `---` or `+++` on the first line). Strips surrounding single
    /// or double quotes from the value. Returns nil when the document has no
    /// front matter, the key is absent, or the value is empty.
    public static func frontMatterValue(forKey key: String, in source: String) -> String? {
        // Scan only the leading front-matter region line by line (it sits at the
        // top and ends at its closing delimiter); never split the whole document
        // — this runs on every render, so an O(document) split would be a hot-path
        // cost. A document without front matter returns after the first line.
        let ns = source as NSString
        guard ns.length > 0 else { return nil }
        let firstLineRange = ns.lineRange(for: NSRange(location: 0, length: 0))
        let opener = ns.substring(with: firstLineRange).trimmingCharacters(in: .whitespacesAndNewlines)
        guard opener == "---" || opener == "+++" else { return nil }

        var cursor = NSMaxRange(firstLineRange)
        while cursor < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
            let line = ns.substring(with: lineRange)
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            // Front matter ends at its OPENER's closing delimiter (YAML
            // `---` closes on `---`/`...`; TOML `+++` on `+++`), matching
            // the parser via the shared rule.
            if MarkdownFrontMatter.closes(opener: opener, line: trimmed) {
                return nil
            }
            if let colon = line.firstIndex(of: ":") {
                let lineKey = line[..<colon].trimmingCharacters(in: .whitespaces)
                if lineKey == key {
                    let value = stripMatchingQuotes(line[line.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines))
                    return value.isEmpty ? nil : value
                }
            }
            let next = NSMaxRange(lineRange)
            if next <= cursor { break }
            cursor = next
        }
        return nil
    }

    private static func stripMatchingQuotes(_ value: String) -> String {
        guard value.count >= 2, let first = value.first, let last = value.last,
              first == last, first == "\"" || first == "'" else {
            return value
        }
        return String(value.dropFirst().dropLast())
    }
}

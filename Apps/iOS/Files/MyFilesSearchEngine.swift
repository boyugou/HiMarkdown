import Foundation

/// One hit from a My Files search: the matched folder or document, plus an
/// optional line excerpt when the match was found in a document's content
/// (nil for a filename match).
struct MyFilesSearchResult: Hashable {
    let item: MyFilesItem
    let snippet: String?
}

/// Searches the My Files subtree for a query, matching folder and document
/// names (substring, case- and diacritic-insensitive) and the text content of
/// `.md` documents. Pure of UIKit so the walk, matching, and ordering are
/// unit-testable against a temporary directory; the browser runs it off the
/// main thread and applies the results to its list.
struct MyFilesSearchEngine {
    let fileManager: FileManager

    init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    /// Documents larger than this are matched by name only — a guard against a
    /// keystroke stalling on a huge file.
    private let maxContentBytes = 2_000_000
    /// Stop walking after this many entries so a pathological tree can't hang.
    private let maxScanned = 8_000

    /// Returns up to `limit` results for `query` within the subtree rooted at
    /// `root`: name matches first (alphabetical), then content-only matches.
    /// Each URL appears once. `isCancelled` is polled so a superseded search
    /// (the user typed another key) abandons its walk promptly.
    func search(
        _ query: String,
        in root: URL,
        limit: Int = 100,
        isCancelled: () -> Bool = { false }
    ) -> [MyFilesSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey, .fileSizeKey]
        guard let enumerator = fileManager.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        var nameMatches: [MyFilesSearchResult] = []
        var contentMatches: [MyFilesSearchResult] = []
        var scanned = 0

        for case let url as URL in enumerator {
            if isCancelled() { return [] }
            scanned += 1
            if scanned > maxScanned { break }

            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDirectory = values?.isDirectory ?? false
            if !isDirectory, url.pathExtension.lowercased() != "md" { continue }

            let item = MyFilesItem(
                url: url,
                isDirectory: isDirectory,
                modifiedDate: values?.contentModificationDate ?? .distantPast,
                size: isDirectory ? 0 : (values?.fileSize ?? 0)
            )

            if item.displayName.foldedContains(trimmed) {
                nameMatches.append(MyFilesSearchResult(item: item, snippet: nil))
            } else if !isDirectory, (values?.fileSize ?? 0) <= maxContentBytes,
                      let content = try? String(contentsOf: url, encoding: .utf8),
                      content.foldedContains(trimmed) {
                contentMatches.append(MyFilesSearchResult(item: item, snippet: Self.snippet(in: content, matching: trimmed)))
            }

            if nameMatches.count + contentMatches.count >= limit * 2 { break }
        }

        let byName: (MyFilesSearchResult, MyFilesSearchResult) -> Bool = {
            $0.item.displayName.localizedStandardCompare($1.item.displayName) == .orderedAscending
        }
        let ordered = nameMatches.sorted(by: byName) + contentMatches.sorted(by: byName)
        return Array(ordered.prefix(limit))
    }

    /// The first line containing the match, stripped of a leading block marker
    /// so the preview reads as prose, then trimmed and clipped, for a one-line
    /// preview under the document's name.
    static func snippet(in content: String, matching query: String) -> String {
        for line in content.split(separator: "\n", omittingEmptySubsequences: false) {
            let text = String(line)
            guard text.foldedContains(query) else { continue }
            let prose = strippingLeadingMarker(from: text.trimmingCharacters(in: .whitespaces))
            return prose.count > 100 ? String(prose.prefix(100)) + "\u{2026}" : prose
        }
        return ""
    }

    /// Drops a single leading Markdown block marker (heading, blockquote, bullet,
    /// task box, or ordered number) so a search preview shows the line's text
    /// rather than its syntax. A marker must be followed by whitespace to count,
    /// so "-5 degrees" or "1.5x" is left intact.
    static func strippingLeadingMarker(from line: String) -> String {
        let patterns = [
            #"^#{1,6}\s+"#,                // heading
            #"^>\s+"#,                     // blockquote
            #"^[-*+]\s+\[[ xX]\]\s+"#,     // task item
            #"^[-*+]\s+"#,                 // bullet
            #"^\d+[.)]\s+"#                // ordered item
        ]
        for pattern in patterns {
            if let range = line.range(of: pattern, options: .regularExpression) {
                return String(line[range.upperBound...])
            }
        }
        return line
    }
}

private extension String {
    /// Case- and diacritic-insensitive substring test, matching how a reader
    /// expects "cafe" to find "Café".
    func foldedContains(_ needle: String) -> Bool {
        range(of: needle, options: [.caseInsensitive, .diacriticInsensitive], range: nil, locale: .current) != nil
    }
}

import Foundation
import MarkdownCore
import PlatformKit

/// One hit from a My Files search: the matched folder or document, plus an
/// optional line excerpt when the match was found in a document's content
/// (nil for a filename match).
struct MyFilesSearchResult: Hashable {
    struct ContentMatch: Hashable {
        let query: String
        let snippet: String
    }

    let item: MyFilesItem
    let match: ContentMatch?
    var snippet: String? { match?.snippet }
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

    /// Returns up to `limit` results for `query` in the folders `roots` and everything
    /// below them: name matches first (alphabetical), then content-only matches.
    /// Each URL appears once. `isCancelled` is polled so a superseded search
    /// (the user typed another key) abandons its walk promptly.
    func search(
        _ query: String,
        in roots: [URL],
        limit: Int = 100,
        isCancelled: () -> Bool = { false }
    ) -> [MyFilesSearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, limit > 0, !isCancelled() else { return [] }

        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        var names: [MyFilesItem] = []
        var candidates: [MyFilesItem] = []
        let resourceKeys = Set(keys)
        var scanned = 0
        // One added folder can be inside another.
        var seen: Set<String> = []

        scan: for root in roots {
            guard let enumerator = fileManager.enumerator(
                at: root,
                includingPropertiesForKeys: keys,
                options: .skipsPackageDescendants
            ) else { continue }
            for case let entry as URL in enumerator {
                if isCancelled() { return [] }
                if roots.count > 1, !seen.insert(entry.resolvingSymlinksInPath().path).inserted {
                    if entry.hasDirectoryPath { enumerator.skipDescendants() }
                    continue
                }
                scanned += 1
                if scanned > maxScanned { break scan }

                let url = MyFilesStore.documentURL(of: entry)
                let values = try? entry.resourceValues(forKeys: resourceKeys)
                let isDirectory = values?.isDirectory ?? false
                if url.lastPathComponent.hasPrefix(".") {
                    if isDirectory { enumerator.skipDescendants() }
                    continue
                }
                if !isDirectory, !MarkdownFileTypes.isDocument(url) { continue }

                let item = MyFilesItem(
                    url: url,
                    isDirectory: isDirectory,
                    modifiedDate: values?.contentModificationDate ?? .distantPast,
                    size: isDirectory ? 0 : (values?.fileSize ?? 0),
                    isDownloaded: isDirectory || (url == entry && !MyFilesStore.isDataless(entry))
                )

                if Self.match(trimmed, in: item.displayName) != nil {
                    names.append(item)
                } else if values?.isRegularFile == true, let size = values?.fileSize, size <= maxContentBytes,
                          url == entry, !MyFilesStore.isDataless(entry) {
                    // A search must not download a whole folder from the cloud.
                    candidates.append(item)
                }
            }
        }

        // Rank names before opening any bodies. A common word in early files
        // must not push a later filename out of the result limit.
        func byName(_ lhs: MyFilesItem, _ rhs: MyFilesItem) -> Bool {
            let order = lhs.displayName.localizedStandardCompare(rhs.displayName)
            return order == .orderedSame ? lhs.url.path < rhs.url.path : order == .orderedAscending
        }
        var results = names.sorted(by: byName).prefix(limit).map { MyFilesSearchResult(item: $0, match: nil) }
        guard results.count < limit else { return results }
        for item in candidates.sorted(by: byName) {
            if isCancelled() { return [] }
            guard let bytes = try? Data(contentsOf: item.url, options: .mappedIfSafe),
                  bytes.count <= maxContentBytes, let decoded = MarkdownFileEncoding.decode(bytes) else { continue }
            let text = LineEnding.lf.normalizedTextForSaving(decoded.text)
            guard let range = Self.match(trimmed, in: text) else { continue }
            let hit = MyFilesSearchResult.ContentMatch(query: trimmed, snippet: Self.snippet(in: text, range: range))
            results.append(MyFilesSearchResult(item: item, match: hit))
            if results.count == limit { break }
        }
        return results
    }

    /// Both the browser and the live document use the same matching rules.
    static func match(_ query: String, in text: String) -> Range<String.Index>? {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    }

    private static func snippet(in text: String, range: Range<String.Index>) -> String {
        let line = text.lineRange(for: range.lowerBound..<range.lowerBound)
        let firstWindowEnd = text.index(line.lowerBound, offsetBy: 100, limitedBy: line.upperBound) ?? line.upperBound
        let matchLength = text[range.lowerBound..<min(line.upperBound, range.upperBound)].prefix(100).count
        let before = min(30, 100 - matchLength)
        let start = range.upperBound <= firstWindowEnd
            ? line.lowerBound
            : text.index(range.lowerBound, offsetBy: -before, limitedBy: line.lowerBound) ?? line.lowerBound
        let end = text.index(start, offsetBy: 100, limitedBy: line.upperBound) ?? line.upperBound
        let prefix = text[start..<range.lowerBound]
        let leading = start == line.lowerBound
            ? strippingLeadingMarker(from: String(prefix.drop(while: { $0.isWhitespace })))
            : "…" + prefix
        let excerpt = (leading + text[range.lowerBound..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
        return end < line.upperBound && !text[end].isNewline ? excerpt + "…" : excerpt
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

import Foundation

/// One content-search hit: a file, the 1-based line it occurs on, that line's
/// text, and the matched character range within the line (for highlighting).
struct WorkspaceSearchMatch: Identifiable, Equatable, Sendable {
    let id = UUID()
    let fileURL: URL
    let lineNumber: Int
    let lineText: String
    /// Match range within `lineText` (for highlighting).
    let range: NSRange
    /// Match range within the whole file (UTF-16 offsets), for scrolling the
    /// editor to the hit after opening the file.
    let documentRange: NSRange

    static func == (lhs: WorkspaceSearchMatch, rhs: WorkspaceSearchMatch) -> Bool {
        lhs.fileURL == rhs.fileURL && lhs.lineNumber == rhs.lineNumber
            && lhs.lineText == rhs.lineText && lhs.range == rhs.range
            && lhs.documentRange == rhs.documentRange
    }
}

/// A file's content-search hits, grouped for display.
struct WorkspaceSearchFileResult: Identifiable, Equatable, Sendable {
    var id: URL { fileURL }
    let fileURL: URL
    let matches: [WorkspaceSearchMatch]
}

/// The main-actor-gathered inputs for a folder content search, bundled so the
/// disk read and matching can run off the main actor.
///
/// `accessURL` is the bookmark-resolved folder URL whose security scope the
/// off-main read holds; `files` is the ordered, flattened file set to read;
/// `openTexts` maps a file's standardized path to the in-memory text of an open
/// document, so unsaved edits are searched instead of the stale bytes on disk.
/// All fields are value types, so the bundle is `Sendable` and crosses the
/// actor boundary without data races.
struct WorkspaceSearchInput: Sendable {
    let accessURL: URL
    let files: [URL]
    let openTexts: [String: String]
}

/// Match-precision toggles for a folder content search. Defaults reproduce the
/// plain case-insensitive substring behavior, so an unconfigured search is
/// unchanged. `wholeWord` and `regex` compose: with both set, the query is
/// treated as a regular expression and wrapped in word boundaries.
struct WorkspaceSearchOptions: Equatable, Sendable {
    var caseSensitive: Bool = false
    var wholeWord: Bool = false
    var regex: Bool = false

    static let `default` = WorkspaceSearchOptions()
}

struct WorkspaceSearchRequest: Equatable {
    let query: String
    let options: WorkspaceSearchOptions
}

enum WorkspaceSearchPresentation: Equatable {
    case idle
    case searching(WorkspaceSearchRequest)
    case finished(WorkspaceSearchRequest, [WorkspaceSearchFileResult])

    var request: WorkspaceSearchRequest? {
        switch self {
        case .idle: nil
        case .searching(let request), .finished(let request, _): request
        }
    }

    func forRequest(_ currentRequest: WorkspaceSearchRequest) -> Self {
        request == currentRequest ? self : .idle
    }
}

/// Content search across workspace files, with optional case-sensitivity,
/// whole-word, and regular-expression matching.
///
/// Pure logic over already-read `(URL, contents)` pairs so the line-splitting,
/// match-finding, and grouping are unit-testable without disk access; the
/// caller reads file contents under the folder's security scope. The total
/// match count is capped so a broad query over a large folder stays bounded.
enum WorkspaceSearch {
    static let matchLimit = 500

    /// The query compiled to its matching strategy, built once per search and
    /// reused across every line of every file. `.invalid` is the compile result
    /// for a malformed regular expression — the search then yields no matches.
    private enum CompiledQuery {
        case literal(String, caseInsensitive: Bool)
        case regex(NSRegularExpression)
        case invalid
    }

    /// Whether the prepared query is nonempty and can be compiled with the
    /// selected matching options.
    static func isValidQuery(_ query: String, options: WorkspaceSearchOptions) -> Bool {
        if case .invalid = compile(prepared(query, options: options), options: options) { return false }
        return true
    }

    /// Reads `input`'s files off the main actor (holding the folder's security
    /// scope), substitutes the in-memory text of any open document, and matches
    /// `query`. `nonisolated` so the whole disk-read-plus-match runs off-main;
    /// results are identical to reading on-main and calling ``search(query:in:options:)``.
    nonisolated static func search(
        query: String,
        input: WorkspaceSearchInput,
        options: WorkspaceSearchOptions = .default
    ) -> [WorkspaceSearchFileResult] {
        let diskContents = WorkspaceFolderService.readContents(accessURL: input.accessURL, files: input.files)
        guard !Task.isCancelled else { return [] }
        var diskByPath: [String: String] = [:]
        for entry in diskContents {
            diskByPath[entry.url.standardizedFileURL.path] = entry.text
        }
        // Search each file's in-memory text when it is open, falling back to the
        // disk read otherwise. Iterating `input.files` (not just the disk
        // survivors) means an open document with unsaved edits is still searched
        // even when its on-disk copy was skipped by the read filters (too large,
        // non-UTF-8, or missing) — otherwise the user would see zero hits in a
        // file they have open and edited.
        let contents: [(url: URL, text: String)] = input.files.compactMap { url in
            let path = url.standardizedFileURL.path
            if let openText = input.openTexts[path] { return (url, openText) }
            if let diskText = diskByPath[path] { return (url, diskText) }
            return nil
        }
        return search(query: query, in: contents, options: options)
    }

    static func search(
        query: String,
        in contents: [(url: URL, text: String)],
        options: WorkspaceSearchOptions = .default
    ) -> [WorkspaceSearchFileResult] {
        let prepared = prepared(query, options: options)
        guard !prepared.isEmpty else { return [] }
        let compiled = compile(prepared, options: options)
        if case .invalid = compiled { return [] }

        var results: [WorkspaceSearchFileResult] = []
        var remaining = matchLimit

        for entry in contents {
            guard !Task.isCancelled else { return [] }
            guard remaining > 0 else { break }
            let matches = matches(of: compiled, in: entry.text, fileURL: entry.url, limit: remaining)
            guard !matches.isEmpty else { continue }
            remaining -= matches.count
            results.append(WorkspaceSearchFileResult(fileURL: entry.url, matches: matches))
        }
        return Task.isCancelled ? [] : results
    }

    /// A regex query keeps significant leading/trailing whitespace; a literal
    /// query is trimmed so stray spaces in the field don't suppress all hits.
    private static func prepared(_ query: String, options: WorkspaceSearchOptions) -> String {
        options.regex ? query : query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func compile(_ query: String, options: WorkspaceSearchOptions) -> CompiledQuery {
        guard !query.isEmpty else { return .invalid }
        guard options.regex || options.wholeWord else {
            return .literal(query, caseInsensitive: !options.caseSensitive)
        }
        let base = options.regex ? query : NSRegularExpression.escapedPattern(for: query)
        // Whole-word: require the match to not be adjacent to a word character.
        // `\b...\b` fails for any query whose first or last character is itself a
        // non-word character (`c++`, `@name`, `.env`, `C#`) — a `+`/`@`/`.` next
        // to a space is no word boundary, so the query could never match. The
        // not-preceded/not-followed-by-`\w` lookarounds are equivalent to `\b` for
        // word-char-edged queries and correct for punctuation-edged ones.
        let pattern = options.wholeWord ? "(?<!\\w)(?:\(base))(?!\\w)" : base
        let regexOptions: NSRegularExpression.Options = options.caseSensitive ? [] : [.caseInsensitive]
        guard let expression = try? NSRegularExpression(pattern: pattern, options: regexOptions) else {
            return .invalid
        }
        return .regex(expression)
    }

    private static func matches(
        of compiled: CompiledQuery,
        in text: String,
        fileURL: URL,
        limit: Int
    ) -> [WorkspaceSearchMatch] {
        var matches: [WorkspaceSearchMatch] = []
        // `.byLines` recognizes every line terminator (LF, CRLF, and a bare CR),
        // so a CR-only file is split into real lines instead of collapsing to one;
        // `lineRange.location` is the line's UTF-16 offset for the hit's range.
        let ns = text as NSString
        var lineNumber = 0
        ns
            .enumerateSubstrings(
                in: NSRange(location: 0, length: ns.length),
                options: [.byLines]
            ) { line, lineRange, _, stop in
                lineNumber += 1
                guard !Task.isCancelled, matches.count < limit else { stop.pointee = true; return }
                matches += lineMatches(
                    compiled, line: line ?? "", lineNumber: lineNumber,
                    lineStart: lineRange.location, fileURL: fileURL, limit: limit - matches.count
                )
                if matches.count >= limit { stop.pointee = true }
            }
        return matches
    }

    /// All matches within a single `line`, capped at `limit`. `lineStart` is the
    /// line's UTF-16 offset within the file, used to build each hit's absolute
    /// `documentRange`.
    private static func lineMatches(
        _ compiled: CompiledQuery, line: String, lineNumber: Int,
        lineStart: Int, fileURL: URL, limit: Int
    ) -> [WorkspaceSearchMatch] {
        guard limit > 0 else { return [] }
        let nsLine = line as NSString
        var found: [WorkspaceSearchMatch] = []
        func append(_ range: NSRange) {
            found.append(WorkspaceSearchMatch(
                fileURL: fileURL,
                lineNumber: lineNumber,
                lineText: line,
                range: range,
                documentRange: NSRange(location: lineStart + range.location, length: range.length)
            ))
        }
        switch compiled {
        case .invalid:
            break
        case let .literal(query, caseInsensitive):
            let searchOptions: NSString.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
            var searchStart = 0
            while searchStart <= nsLine.length, found.count < limit {
                let searchRange = NSRange(location: searchStart, length: nsLine.length - searchStart)
                let hit = nsLine.range(of: query, options: searchOptions, range: searchRange)
                guard hit.location != NSNotFound else { break }
                append(hit)
                searchStart = hit.location + max(hit.length, 1)
            }
        case let .regex(expression):
            let full = NSRange(location: 0, length: nsLine.length)
            for result in expression.matches(in: line, options: [], range: full) {
                guard found.count < limit else { break }
                // A zero-width match (e.g. `a*` on a line with no `a`) is not a
                // useful "found here" hit, so it is dropped.
                guard result.range.length > 0 else { continue }
                append(result.range)
            }
        }
        return found
    }
}

import Foundation

/// Navigation uses the full file offset. The results list keeps only a
/// short excerpt around each hit, including repeated hits in one paragraph.
struct WorkspaceSearchMatch: Identifiable, Equatable, Sendable {
    let id = UUID()
    let fileURL: URL
    let lineNumber: Int
    let lineText: String
    /// Visible highlight in the excerpt, in UTF-16 units.
    let range: NSRange
    /// Match range within the whole file (UTF-16 offsets), for scrolling the
    /// editor to the hit after opening the file.
    let documentRange: NSRange

    // The preview may contain ellipses, expanded tabs and only the first
    // part of a long match. Keep the actual passage for navigation.
    fileprivate let passage: String
    fileprivate let offsetInPassage: Int
    fileprivate let requiresWholeLine: Bool

    /// The file can change while the results are on screen. Prefer the
    /// original passage, or follow it if it has one unambiguous new location.
    func selection(in source: String) -> NSRange? {
        let text = source as NSString
        let original = NSRange(location: documentRange.location - offsetInPassage, length: passage.utf16.count)
        let location: Int
        if NSMaxRange(original) <= text.length,
           text.compare(passage, options: .literal, range: original) == .orderedSame {
            location = original.location
        } else {
            let first = text.range(of: passage, options: .literal)
            guard first.location != NSNotFound,
                  text.range(of: passage, options: [.literal, .backwards]) == first else { return nil }
            location = first.location
        }
        if requiresWholeLine {
            var start = 0, end = 0
            text.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
            guard location == start, end - start == original.length else { return nil }
        }
        let range = NSRange(location: location + offsetInPassage, length: documentRange.length)
        return text.rangeOfComposedCharacterSequences(for: range) == range ? range : nil
    }

    static func == (lhs: WorkspaceSearchMatch, rhs: WorkspaceSearchMatch) -> Bool {
        lhs.fileURL == rhs.fileURL && lhs.lineNumber == rhs.lineNumber
            && lhs.lineText == rhs.lineText && lhs.range == rhs.range
            && lhs.documentRange == rhs.documentRange && lhs.passage == rhs.passage
            && lhs.offsetInPassage == rhs.offsetInPassage && lhs.requiresWholeLine == rhs.requiresWholeLine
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

/// Search either buffered text or a stream of files in folder order.
/// The match limit applies to the entire query.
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

    nonisolated static func search(
        query: String,
        input: WorkspaceSearchInput,
        options: WorkspaceSearchOptions = .default
    ) -> [WorkspaceSearchFileResult] {
        search(query: query, options: options) { visit in
            WorkspaceFolderService.visitSearchFiles(in: input, visit: visit)
        }
    }

    static func search(
        query: String,
        in contents: [(url: URL, text: String)],
        options: WorkspaceSearchOptions = .default
    ) -> [WorkspaceSearchFileResult] {
        search(query: query, options: options) { visit in
            for entry in contents {
                if !visit(entry.url, entry.text) { break }
            }
        }
    }

    private static func search(
        query: String, options: WorkspaceSearchOptions, read: (_ visit: (URL, String) -> Bool) -> Void
    ) -> [WorkspaceSearchFileResult] {
        guard !Task.isCancelled else { return [] }
        let compiled = compile(prepared(query, options: options), options: options)
        if case .invalid = compiled { return [] }
        var results: [WorkspaceSearchFileResult] = []
        var remaining = matchLimit
        read { url, text in
            guard !Task.isCancelled else { return false }
            let found = matches(of: compiled, in: text, fileURL: url, limit: remaining)
            if !found.isEmpty {
                results.append(WorkspaceSearchFileResult(fileURL: url, matches: found))
                remaining -= found.count
            }
            return remaining > 0 && !Task.isCancelled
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

    /// Keep enough context to recognize the passage without pushing the
    /// match off the right edge of a one-line search result. Bound work for
    /// very long lines before building attributed strings on the main actor.
    private static func excerpt(
        in line: NSString,
        for hit: NSRange
    ) -> (text: String, highlight: NSRange, passage: String, offset: Int) {
        let left = max(0, hit.location - 22)
        let right = min(line.length, hit.location + 104)
        let window = line.rangeOfComposedCharacterSequences(for: NSRange(location: left, length: right - left))
        let snippet = line.substring(with: window) as NSString
        let visible = snippet.rangeOfComposedCharacterSequences(for: NSRange(
            location: hit.location - window.location,
            length: min(hit.length, NSMaxRange(window) - hit.location)
        ))
        let prefix = snippet.substring(to: visible.location).drop(while: \.isWhitespace)
        let leading = window.location > 0 ? "…" : ""
        let trailing = NSMaxRange(window) < line.length ? "…" : ""
        let text = "\(leading)\(prefix)\(snippet.substring(from: visible.location))\(trailing)"
        let highlight = NSRange(location: leading.utf16.count + prefix.utf16.count, length: visible.length)
        let display = text.contains("\t") ? text.replacingOccurrences(of: "\t", with: " ") : text
        let passage = NSMaxRange(hit) <= NSMaxRange(window)
            ? snippet as String
            : line.substring(with: NSUnionRange(window, hit))
        return (display, highlight, passage, hit.location - window.location)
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
        // An anchor, word boundary or lookaround can depend on text outside
        // the preview. Share the line between those hits instead of evaluating
        // an arbitrary expression again on the editor's main thread.
        let needsLine: Bool
        if case .regex = compiled { needsLine = true } else { needsLine = false }
        var found: [WorkspaceSearchMatch] = []
        func append(_ match: NSRange) {
            // A regex can match several scalars of one emoji. The result,
            // the highlighted excerpt and the edit must all cover that glyph.
            if let last = found.last, lineStart + NSMaxRange(match) <= NSMaxRange(last.documentRange) { return }
            let range = nsLine.rangeOfComposedCharacterSequences(for: match)
            let preview = excerpt(in: nsLine, for: range)
            found.append(WorkspaceSearchMatch(
                fileURL: fileURL,
                lineNumber: lineNumber,
                lineText: preview.text,
                range: preview.highlight,
                documentRange: NSRange(location: lineStart + range.location, length: range.length),
                passage: needsLine ? line : preview.passage,
                offsetInPassage: needsLine ? range.location : preview.offset,
                requiresWholeLine: needsLine
            ))
        }
        switch compiled {
        case .invalid:
            break
        case let .literal(query, caseInsensitive):
            let searchOptions: NSString.CompareOptions = caseInsensitive ? [.caseInsensitive] : []
            var searchStart = 0
            while searchStart <= nsLine.length, found.count < limit, !Task.isCancelled {
                let searchRange = NSRange(location: searchStart, length: nsLine.length - searchStart)
                let hit = nsLine.range(of: query, options: searchOptions, range: searchRange)
                guard hit.location != NSNotFound else { break }
                append(hit)
                searchStart = hit.location + max(hit.length, 1)
            }
        case let .regex(expression):
            let full = NSRange(location: 0, length: nsLine.length)
            expression.enumerateMatches(in: line, options: [.reportProgress], range: full) { result, _, stop in
                if Task.isCancelled { stop.pointee = true; return }
                // Ignore progress notifications and zero-width matches.
                guard let result, result.range.length > 0 else { return }
                append(result.range)
                if found.count >= limit { stop.pointee = true }
            }
        }
        return found
    }
}

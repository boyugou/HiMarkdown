import Foundation
import MarkdownCore
import MarkdownRender

/// Pure logic for code-fence language autocompletion: the set of completable
/// language identifiers, detection of whether the caret sits on a fence
/// info-string, and prefix filtering. The AppKit wiring
/// (`MarkdownTextView`'s completion overrides) calls into this so the matching
/// rules are unit-testable without a live text view.
public enum CodeFenceLanguageCompletion {
    /// All completable language identifiers (canonical names + aliases).
    public static var languages: [String] { SyntaxHighlightDispatcher.allLanguages }

    /// The default code-fence language inserted when no language is specified
    /// (an empty info string).
    public static let defaultLanguage = ""

    /// Keeps trailing fence options from occupying the language slot.
    public static let explicitPlainTextLanguage = "text"

    /// Normalizes a raw language identifier to a known completable language,
    /// lowercased and trimmed, falling back to `defaultLanguage` when it is
    /// empty or not a recognized language.
    public static func sanitized(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, languages.contains(trimmed) else { return defaultLanguage }
        return trimmed
    }

    /// Returns the entire language token and its prefix up to the caret.
    /// The caller checks that the line opens a fence in the document.
    public static func infoStringContext(in text: String, caretLocation: Int) -> (range: NSRange, prefix: String)? {
        let source = text as NSString
        guard let token = languageToken(in: source, at: caretLocation),
              (token.range.location...NSMaxRange(token.range)).contains(caretLocation) else { return nil }
        let prefixRange = NSRange(location: token.range.location, length: caretLocation - token.range.location)
        return (token.range, source.substring(with: prefixRange))
    }

    static func languageToken(
        in source: NSString,
        at location: Int,
        allowingQuote: Bool = false
    ) -> (line: NSRange, range: NSRange)? {
        guard (0...source.length).contains(location) else { return nil }
        var start = 0
        var end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: location, length: 0))
        let fenceStart = allowingQuote
            ? NSMaxRange(MarkdownBlockquote.markerRun(atLineStart: start, in: source).range)
            : start
        var markerStart = fenceStart
        while markerStart < end {
            let unit = source.character(at: markerStart)
            guard unit == 0x20 || unit == 0x09 || unit == 0xFEFF else { break }
            markerStart += 1
            if markerStart - fenceStart > 3 { return nil }
        }
        guard markerStart < end else { return nil }
        let first = source.character(at: markerStart)
        guard first == 0x60 || first == 0x7E else { return nil }
        let line = NSRange(location: start, length: end - start)
        let inner = NSRange(location: fenceStart, length: end - fenceStart)
        guard let marker = MarkdownFenceMarkerParser.marker(in: source.substring(with: inner)) else { return nil }
        let infoStart = markerStart + marker.length
        let info = source.substring(with: NSRange(location: infoStart, length: end - infoStart))
        let leadingSpace = info.prefix(while: \.isWhitespace)
        let token = info.dropFirst(leadingSpace.count).prefix { !$0.isWhitespace }
        return (line, NSRange(location: infoStart + leadingSpace.utf16.count, length: token.utf16.count))
    }

    /// Languages whose identifier starts with `prefix` (case-insensitive),
    /// sorted. An empty prefix returns the full list.
    public static func matches(forPrefix prefix: String) -> [String] {
        let lowered = prefix.lowercased()
        guard !lowered.isEmpty else { return languages }
        return languages.filter { $0.hasPrefix(lowered) }
    }
}

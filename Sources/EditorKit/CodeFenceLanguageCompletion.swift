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

    /// Normalizes a raw language identifier to a known completable language,
    /// lowercased and trimmed, falling back to `defaultLanguage` when it is
    /// empty or not a recognized language.
    public static func sanitized(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty, languages.contains(trimmed) else { return defaultLanguage }
        return trimmed
    }

    /// When `caretLocation` sits on an opening code-fence line, within the
    /// info-string region (immediately after the ``` / ~~~ run, before any
    /// whitespace), returns the info-string's character range up to the caret
    /// and the typed prefix. Returns `nil` otherwise — including when the
    /// info-string already contains a space (the language token is complete) so
    /// completion doesn't fire mid-sentence on a non-fence line.
    ///
    /// A "fence line" is any line whose first non-whitespace run is three or
    /// more backticks or tildes; distinguishing opening from closing fences
    /// needs document context the caret-local check intentionally skips, which
    /// is harmless (a closing fence carries no language the user would type).
    public static func infoStringContext(in text: String, caretLocation: Int) -> (range: NSRange, prefix: String)? {
        let ns = text as NSString
        guard caretLocation >= 0, caretLocation <= ns.length else { return nil }
        let lineRange = ns.lineRange(for: NSRange(location: caretLocation, length: 0))
        // Work within the line excluding its trailing newline.
        var lineEnd = NSMaxRange(lineRange)
        while lineEnd > lineRange.location {
            let c = ns.character(at: lineEnd - 1)
            if c == 0x0A || c == 0x0D { lineEnd -= 1 } else { break }
        }

        var i = lineRange.location
        // Skip leading whitespace (indented fences are allowed up to 3 spaces;
        // we don't enforce the exact CommonMark indent here).
        while i < lineEnd {
            let c = ns.character(at: i)
            if c == 0x20 || c == 0x09 { i += 1 } else { break }
        }
        // Require a run of >= 3 backticks or tildes.
        guard i < lineEnd else { return nil }
        let fenceChar = ns.character(at: i)
        guard fenceChar == 0x60 /* ` */ || fenceChar == 0x7E /* ~ */ else { return nil }
        var runLength = 0
        while i < lineEnd, ns.character(at: i) == fenceChar { i += 1; runLength += 1 }
        guard runLength >= 3 else { return nil }

        let infoStart = i
        guard caretLocation >= infoStart else { return nil }
        // The info string is a single token; a whitespace before the caret means
        // the language is already typed (or it's a closing/odd fence).
        var j = infoStart
        while j < caretLocation {
            let c = ns.character(at: j)
            if c == 0x20 || c == 0x09 { return nil }
            j += 1
        }
        let range = NSRange(location: infoStart, length: caretLocation - infoStart)
        return (range, ns.substring(with: range))
    }

    /// Languages whose identifier starts with `prefix` (case-insensitive),
    /// sorted. An empty prefix returns the full list.
    public static func matches(forPrefix prefix: String) -> [String] {
        let lowered = prefix.lowercased()
        guard !lowered.isEmpty else { return languages }
        return languages.filter { $0.hasPrefix(lowered) }
    }
}

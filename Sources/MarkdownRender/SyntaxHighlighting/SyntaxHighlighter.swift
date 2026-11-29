import Foundation
import PlatformKit
import MarkdownCore

/// A per-language tokenizer for fenced code blocks. Implementations are
/// intentionally simple manual scanners — accuracy "good enough for a glance"
/// is the target, not full lexical correctness.
public protocol SyntaxHighlighter {
    /// Lowercase language identifiers accepted from the markdown fence (e.g.
    /// `["python", "py"]`). Matched case-insensitively by the dispatcher.
    static var languages: [String] { get }

    /// Returns tokens with ranges relative to `source`. Categories the
    /// tokenizer cannot classify are omitted; the renderer leaves those
    /// ranges in the default monospaced code-block style.
    static func tokens(in source: String) -> [SyntaxToken]
}

/// Resolves a fence language identifier to one of the registered
/// `SyntaxHighlighter` implementations and tokenizes the body.
///
/// Returns `nil` when the language is missing or unrecognized — callers treat
/// that as "leave the existing monospaced styling in place."
public enum SyntaxHighlightDispatcher {
    private static var registry: [SyntaxHighlighter.Type] { [
        SwiftSyntaxHighlighter.self,
        PythonSyntaxHighlighter.self,
        JavaScriptSyntaxHighlighter.self,
        JSONSyntaxHighlighter.self,
        BashSyntaxHighlighter.self,
        GoSyntaxHighlighter.self,
        CFamilySyntaxHighlighter.self,
        JavaSyntaxHighlighter.self,
        KotlinSyntaxHighlighter.self,
        CSharpSyntaxHighlighter.self,
        PHPSyntaxHighlighter.self,
        RustSyntaxHighlighter.self,
        SQLSyntaxHighlighter.self,
        RubySyntaxHighlighter.self,
        YAMLSyntaxHighlighter.self,
        TOMLSyntaxHighlighter.self,
        MarkdownSyntaxHighlighter.self,
        HTMLSyntaxHighlighter.self,
        CSSSyntaxHighlighter.self
    ] }

    /// Every language identifier (canonical names and aliases) the dispatcher
    /// recognizes, sorted and deduplicated. Backs code-fence language
    /// autocompletion.
    public static var allLanguages: [String] {
        Array(Set(registry.flatMap { $0.languages })).sorted()
    }

    public static func tokens(in source: String, language: String?) -> [SyntaxToken]? {
        guard let language, let key = normalize(language) else { return nil }
        for highlighter in registry where highlighter.languages.contains(key) {
            return highlighter.tokens(in: source)
        }
        return nil
    }

    /// Trims surrounding whitespace, lowercases, and drops anything after the
    /// first whitespace run — fences sometimes carry `swift wrap=true` style
    /// hints that should not defeat language lookup.
    private static func normalize(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let firstWord = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? trimmed
        return firstWord.lowercased()
    }
}

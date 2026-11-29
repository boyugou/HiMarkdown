import Foundation

public struct MarkdownSyntaxOptions: Equatable, Sendable {
    public static let `default` = MarkdownSyntaxOptions()

    public var subscriptText: Bool = true
    public var superscript: Bool = true
    public var highlight: Bool = true
    public var inlineMath: Bool = true
    public var footnotes: Bool = true
    /// Automatic recognition of *bare* URLs, `www.` links, and bare email
    /// addresses (e.g. `https://example.com` or `a@b.com` typed without any
    /// `<…>` or `[](…)` markup). When off, those stay plain text while explicit
    /// `<url>` autolinks and `[title](url)` links still work.
    public var autolinks: Bool = true
    /// Opt-in LaTeX-style math delimiters: `\(…\)` for inline math and
    /// `\[…\]` for display math. Off by default because `\(` and `\[` overlap
    /// with the backslash-escape syntax `\(` / `\[` (literal parens/brackets).
    /// Enabling treats `\(` and `\[` as math openers when followed by content
    /// and a matching `\)` / `\]` closer; the escape behavior remains in
    /// effect when not paired.
    public var latexMathDelimiters: Bool = false

    public init(
        subscriptText: Bool = true,
        superscript: Bool = true,
        highlight: Bool = true,
        inlineMath: Bool = true,
        footnotes: Bool = true,
        autolinks: Bool = true,
        latexMathDelimiters: Bool = false
    ) {
        self.subscriptText = subscriptText
        self.superscript = superscript
        self.highlight = highlight
        self.inlineMath = inlineMath
        self.footnotes = footnotes
        self.autolinks = autolinks
        self.latexMathDelimiters = latexMathDelimiters
    }
}

import Foundation
import MarkdownCore
import PlatformKit

/// Manual HTML / XML tokenizer. Recognizes `<!-- -->` comments, tag names as
/// keywords, attribute names as attributes, and quoted attribute values as
/// strings. Doctype and processing instructions are colored as comments.
public enum HTMLSyntaxHighlighter: SyntaxHighlighter {
    public static let languages: [String] = ["html", "xml", "svg", "htm", "xhtml"]

    public static func tokens(in source: String) -> [SyntaxToken] {
        var scanner = SyntaxScanner(source)
        var tokens: [SyntaxToken] = []

        while !scanner.isAtEnd {
            guard let u = scanner.peek() else { break }

            if u == SyntaxScannerASCII.lt {
                if scanner.matches("<!--"),
                   let range = SyntaxScannerHelpers.scanBlockComment(&scanner, open: "<!--", close: "-->") {
                    tokens.append(SyntaxToken(range: range, kind: .comment))
                    continue
                }
                if scanner.matches("<!") || scanner.matches("<?") {
                    let start = scanner.index
                    while let c = scanner.peek(), c != SyntaxScannerASCII.gt {
                        scanner.advance()
                    }
                    if scanner.peek() == SyntaxScannerASCII.gt { scanner.advance() }
                    tokens.append(SyntaxToken(
                        range: NSRange(location: start, length: scanner.index - start),
                        kind: .comment
                    ))
                    continue
                }
                scanTag(&scanner, tokens: &tokens)
                continue
            }

            scanner.advance()
        }

        return tokens
    }

    private static func scanTag(_ scanner: inout SyntaxScanner, tokens: inout [SyntaxToken]) {
        guard scanner.peek() == SyntaxScannerASCII.lt else { return }
        scanner.advance()
        if scanner.peek() == SyntaxScannerASCII.slash { scanner.advance() }

        if let nameRange = SyntaxScannerHelpers.scanIdentifier(&scanner) {
            tokens.append(SyntaxToken(range: nameRange, kind: .keyword))
        }

        while !scanner.isAtEnd {
            let c = scanner.peek()
            if c == SyntaxScannerASCII.gt {
                scanner.advance()
                return
            }
            if c == SyntaxScannerASCII.slash {
                scanner.advance()
                continue
            }
            if c == SyntaxScannerASCII.space || c == SyntaxScannerASCII.tab
                || c.map(SyntaxScannerASCII.isLineBreak) == true {
                scanner.advance()
                continue
            }
            if let nameRange = SyntaxScannerHelpers.scanIdentifier(&scanner) {
                tokens.append(SyntaxToken(range: nameRange, kind: .attribute))
                if scanner.peek() == 0x3D { // '='
                    scanner.advance()
                    if scanner.peek() == SyntaxScannerASCII.quote,
                       let range = SyntaxScannerHelpers.scanQuotedString(
                           &scanner,
                           quote: SyntaxScannerASCII.quote,
                           allowsNewlines: true
                       ) {
                        tokens.append(SyntaxToken(range: range, kind: .string))
                    } else if scanner.peek() == SyntaxScannerASCII.apostrophe,
                              let range = SyntaxScannerHelpers.scanQuotedString(
                                  &scanner,
                                  quote: SyntaxScannerASCII.apostrophe,
                                  allowsNewlines: true
                              ) {
                        tokens.append(SyntaxToken(range: range, kind: .string))
                    }
                }
                continue
            }
            scanner.advance()
        }
    }
}

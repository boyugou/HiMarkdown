import XCTest
import MarkdownCore
@testable import MarkdownExport

/// Runs every CommonMark 0.31.2 specification example through the HTML
/// exporter with the non-CommonMark extensions switched off.
///
/// `CommonMarkKnownDeviations` is a ratchet: an example on the list must still
/// differ and an example off it must match, so a fix has to delete its numbers
/// and a regression in a conforming example fails here. Examples whose source
/// contains an entity reference are skipped: the exporter passes references
/// through unchanged and the browser decodes them, so the bytes differ from the
/// specification's pre-decoded output by design.
final class CommonMarkSpecConformanceTests: XCTestCase {
    private struct Example: Decodable {
        let markdown: String
        let html: String
        let example: Int
        let section: String
    }

    private static let coreOptions = MarkdownSyntaxOptions(
        subscriptText: false, superscript: false, highlight: false, inlineMath: false,
        footnotes: false, autolinks: false, latexMathDelimiters: false
    )

    func testEverySpecExampleMatchesExceptTheKnownDeviations() throws {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "Fixtures/commonmark-spec-0.31.2", withExtension: "json")
        )
        let examples = try JSONDecoder().decode([Example].self, from: Data(contentsOf: url))
        XCTAssertEqual(examples.count, 652, "the fixture is the complete 0.31.2 example set")

        var regressions: [Int] = []
        var nowConforming: [Int] = []
        for example in examples where !SpecHTMLNormalizer.containsEntityReference(example.markdown) {
            let actual = SpecHTMLNormalizer.normalize(
                MarkdownHTMLExporter.htmlBody(from: example.markdown, syntaxOptions: Self.coreOptions)
            )
            let expected = SpecHTMLNormalizer.normalize(example.html)
            let matches = actual.unicodeScalars.elementsEqual(expected.unicodeScalars)
            let known = CommonMarkKnownDeviations.examples.contains(example.example)
            if !matches && !known { regressions.append(example.example) }
            if matches && known { nowConforming.append(example.example) }
        }

        XCTAssertEqual(regressions, [], "examples that stopped conforming: fix the regression")
        XCTAssertEqual(
            nowConforming, [],
            "examples that now conform: delete them from CommonMarkKnownDeviations"
        )
    }
}

/// Removes presentation-only differences between the exporter's HTML and the
/// specification's reference HTML (attributes for spell checking and anchors,
/// inline wrapper spans for editor extensions, whitespace the browser
/// collapses) so the comparison sees structure and text only.
private enum SpecHTMLNormalizer {
    private static let rules: [(regex: NSRegularExpression, template: String)] = [
        (#"\s+spellcheck="false""#, ""),
        (#"\s+id="[^"]*""#, ""),
        (#"\s+class="(?![^"]*language-)[^"]*""#, ""),
        (#"<(br|hr)\s*/>"#, "<$1>"),
        (#"<(img[^>]*?)\s*/>"#, "<$1>"),
        (#"\n</code></pre>"#, "</code></pre>"),
        (#"</?span(?:\s[^>]*)?>"#, ""),
        (#">\s+<"#, "><"),
        (#"\n +"#, "\n"),
        (#"(<(?:p|li|h[1-6]|td|th|blockquote)(?:\s[^>]*)?>)\s+"#, "$1"),
        (#"\s+(</(?:p|li|h[1-6]|td|th)>)"#, "$1"),
    ].map { pattern, template in
        // The patterns are literals; a failure here is a programming error.
        (regex: try! NSRegularExpression(pattern: pattern), template: template)
    }

    private static let tag = try! NSRegularExpression(pattern: #"<[^>]*>"#)
    private static let entity = try! NSRegularExpression(
        pattern: #"&[A-Za-z][A-Za-z0-9]*;|&#[0-9xX][0-9A-Fa-f]*;"#
    )

    static func containsEntityReference(_ markdown: String) -> Bool {
        let range = NSRange(markdown.startIndex..., in: markdown)
        return entity.firstMatch(in: markdown, range: range) != nil
    }

    static func normalize(_ html: String) -> String {
        var text = html
        for rule in rules {
            let range = NSRange(text.startIndex..., in: text)
            text = rule.regex.stringByReplacingMatches(in: text, range: range, withTemplate: rule.template)
        }
        return decodeBasicEntities(inTextOutsideTags: text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Decodes the five XML entities and numeric references in the text between
    /// tags in a single pass, so `&amp;lt;` stays `&lt;`.
    private static func decodeBasicEntities(inTextOutsideTags html: String) -> String {
        let ns = html as NSString
        var result = ""
        var cursor = 0
        for match in tag.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            result += decodeText(ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor)))
            result += ns.substring(with: match.range)
            cursor = NSMaxRange(match.range)
        }
        result += decodeText(ns.substring(from: cursor))
        return result
    }

    private static func decodeText(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named = ["lt": "<", "gt": ">", "amp": "&", "quot": "\"", "apos": "'"]
        var result = ""
        var index = text.startIndex
        while index < text.endIndex {
            guard text[index] == "&", let semicolon = text[index...].firstIndex(of: ";") else {
                result.append(text[index])
                index = text.index(after: index)
                continue
            }
            let name = String(text[text.index(after: index)..<semicolon])
            var decoded: String?
            if let value = named[name] {
                decoded = value
            } else if name.hasPrefix("#x") || name.hasPrefix("#X"), let code = UInt32(name.dropFirst(2), radix: 16) {
                decoded = Unicode.Scalar(code).map { String($0) } ?? "\u{FFFD}"
            } else if name.hasPrefix("#"), let code = UInt32(name.dropFirst()) {
                decoded = Unicode.Scalar(code).map { String($0) } ?? "\u{FFFD}"
            }
            if let decoded {
                result += decoded
                index = text.index(after: semicolon)
            } else {
                result.append("&")
                index = text.index(after: index)
            }
        }
        return result
    }
}

import Foundation
import MarkdownCore

/// Word needs to be told which paragraphs and runs are written from right to left.
extension MarkdownDOCXExporter {
    static func applyingWritingDirection(to body: String) -> String {
        let source = body as NSString
        let fullRange = NSRange(location: 0, length: source.length)
        guard MarkdownWritingDirection.containsRightToLeftText(source, in: fullRange) else { return body }
        return replacing(paragraphPattern, in: body) { paragraph in
            guard !paragraph.contains("<w:pStyle w:val=\"CodeBlock\"/>") else { return paragraph }
            let marked = replacing(runPattern, in: paragraph, with: markingRightToLeftRun)
            return direction(ofParagraph: paragraph) == .rightToLeft ? markingRightToLeftParagraph(marked) : marked
        }
    }

    private static let paragraphPattern = try? NSRegularExpression(
        pattern: "<w:p>.*?</w:p>", options: .dotMatchesLineSeparators
    )
    private static let runPattern = try? NSRegularExpression(
        pattern: "<w:r>(?:(?!</w:r>).)*<w:t[ >].*?</w:r>", options: .dotMatchesLineSeparators
    )
    private static let textPattern = try? NSRegularExpression(
        pattern: "<w:t(?: [^>]*)?>(.*?)</w:t>", options: .dotMatchesLineSeparators
    )

    /// The first letter outside code decides, as it does in the editor.
    private static func direction(ofParagraph paragraph: String) -> MarkdownWritingDirection? {
        let source = paragraph as NSString
        let runs = runPattern?.matches(in: paragraph, range: NSRange(location: 0, length: source.length)) ?? []
        for run in runs {
            let xml = source.substring(with: run.range)
            guard !xml.contains("Consolas") else { continue }
            let text = visibleText(ofRun: xml) as NSString
            let range = NSRange(location: 0, length: text.length)
            if let direction = MarkdownWritingDirection.ofFirstLetter(in: text, range: range) { return direction }
        }
        return nil
    }

    private static func visibleText(ofRun run: String) -> String {
        let source = run as NSString
        guard let match = textPattern?.firstMatch(in: run, range: NSRange(location: 0, length: source.length))
        else { return "" }
        // The letters in the name of an entity are not letters of the text.
        return source.substring(with: match.range(at: 1))
            .replacingOccurrences(of: "&#?[a-z0-9]+;", with: " ", options: .regularExpression)
    }

    private static func markingRightToLeftRun(_ run: String) -> String {
        let source = run as NSString
        guard MarkdownWritingDirection.containsRightToLeftText(
            source, in: NSRange(location: 0, length: source.length)
        ) else { return run }
        guard run.contains("</w:rPr>") else {
            return run.replacingOccurrences(of: "<w:r>", with: "<w:r><w:rPr><w:rtl/></w:rPr>")
        }
        // Word has separate bold and italic settings for these scripts.
        return run
            .replacingOccurrences(of: "<w:b/>", with: "<w:b/><w:bCs/>")
            .replacingOccurrences(of: "<w:i/>", with: "<w:i/><w:iCs/>")
            .replacingOccurrences(of: "</w:rPr>", with: "<w:rtl/></w:rPr>")
    }

    /// The schema fixes the order of paragraph properties: the direction precedes these.
    private static func markingRightToLeftParagraph(_ paragraph: String) -> String {
        guard let properties = paragraph.range(of: "<w:pPr>.*?</w:pPr>", options: .regularExpression),
              properties.lowerBound == paragraph.index(paragraph.startIndex, offsetBy: "<w:p>".count) else {
            return "<w:p><w:pPr><w:bidi/></w:pPr>" + paragraph.dropFirst("<w:p>".count)
        }
        let later = ["<w:spacing", "<w:ind", "<w:jc", "<w:rPr>", "</w:pPr>"]
        let place = later.compactMap { paragraph.range(of: $0, range: properties)?.lowerBound }.min()
        guard let place else { return paragraph }
        return paragraph[..<place] + "<w:bidi/>" + paragraph[place...]
    }

    private static func replacing(
        _ pattern: NSRegularExpression?, in text: String, with transform: (String) -> String
    ) -> String {
        let source = text as NSString
        var output = ""
        var end = 0
        for match in pattern?.matches(in: text, range: NSRange(location: 0, length: source.length)) ?? [] {
            output += source.substring(with: NSRange(location: end, length: match.range.location - end))
            output += transform(source.substring(with: match.range))
            end = NSMaxRange(match.range)
        }
        return output + source.substring(from: end)
    }
}

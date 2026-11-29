import Foundation
import MarkdownCore

/// Resolves ⌘-click navigation between a footnote reference (`[^label]`) and its
/// definition (`[^label]: …`). A click on a reference jumps to the definition;
/// a click on a definition jumps to the first reference. Pure and testable.
public enum MarkdownFootnoteNavigation {
    /// Source location of the counterpart of the footnote at `characterLocation`
    /// — the definition for a reference, or the first reference for a definition
    /// — or `nil` when the location is not on a footnote or the counterpart is
    /// absent.
    public static func counterpartLocation(in source: String, characterLocation: Int) -> Int? {
        guard characterLocation >= 0 else { return nil }
        let document = MarkdownParser().parse(source)
        return counterpartLocation(in: document, source: source, characterLocation: characterLocation)
    }

    public static func counterpartLocation(in document: ParsedMarkdown, source: String, characterLocation: Int) -> Int? {
        guard characterLocation >= 0 else { return nil }
        let ns = source as NSString

        // Reference under the caret → its definition.
        for span in document.spans {
            if case let .footnoteReference(label) = span.kind,
               NSLocationInRange(characterLocation, span.sourceRange) {
                return definitionLocation(forLabel: label, in: document, source: ns)
            }
        }

        // Definition under the caret → its first reference.
        for block in document.blocks {
            guard case .footnoteDefinition = block.kind,
                  NSLocationInRange(characterLocation, block.sourceRange),
                  let label = definitionLabel(of: block, source: ns) else {
                continue
            }
            return referenceLocation(forLabel: label, in: document)
        }
        return nil
    }

    private static func definitionLocation(forLabel label: String, in document: ParsedMarkdown, source: NSString) -> Int? {
        for block in document.blocks {
            guard case .footnoteDefinition = block.kind,
                  definitionLabel(of: block, source: source) == label else { continue }
            return block.sourceRange.location
        }
        return nil
    }

    private static func referenceLocation(forLabel label: String, in document: ParsedMarkdown) -> Int? {
        for span in document.spans {
            if case let .footnoteReference(spanLabel) = span.kind, spanLabel == label {
                return span.sourceRange.location
            }
        }
        return nil
    }

    /// Extracts the label from a `[^label]:` definition block's markup line.
    private static func definitionLabel(of block: MarkdownBlock, source: NSString) -> String? {
        guard let markupRange = block.markupRange,
              markupRange.location != NSNotFound,
              markupRange.length > 0,
              NSMaxRange(markupRange) <= source.length else {
            return nil
        }
        let markup = source.substring(with: markupRange).trimmingCharacters(in: .whitespaces)
        guard markup.hasPrefix("[^"), let close = markup.firstIndex(of: "]") else { return nil }
        let start = markup.index(markup.startIndex, offsetBy: 2)
        guard start < close else { return nil }
        return String(markup[start..<close])
    }
}

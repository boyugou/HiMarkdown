import Foundation
import MarkdownCore

/// Resolves navigation between a footnote reference (`[^label]`) and its
/// definition (`[^label]: …`). An editor can retain the initiating reference
/// for the return jump. Without one, a definition leads to its first reference.
public enum MarkdownFootnoteNavigation {
    public struct History {
        private struct Target: Equatable {
            var label: String
            var range: NSRange

            func remapped(through editedRange: NSRange, delta: Int) -> Target? {
                let previousEnd = NSMaxRange(editedRange) - delta
                if previousEnd <= range.location {
                    return Target(label: label, range: NSRange(location: range.location + delta, length: range.length))
                }
                return editedRange.location >= NSMaxRange(range) ? self : nil
            }
        }

        private var targets: [Target] = []

        public init() {}

        /// Shift references after an edit. Drop any directly changed reference.
        public mutating func sourceDidChange(editedRange: NSRange, delta: Int) {
            targets = targets.compactMap { $0.remapped(through: editedRange, delta: delta) }
        }

        fileprivate mutating func follow(label: String, range: NSRange) {
            let target = Target(label: label, range: range)
            targets.removeAll { $0 == target }
            targets.append(target)
        }

        fileprivate mutating func returnRange(for label: String) -> NSRange? {
            guard let index = targets.lastIndex(where: { $0.label == label }) else { return nil }
            let range = targets[index].range
            // Returning past an intervening visit also closes that visit.
            targets.removeSubrange(index...)
            return range
        }
    }

    /// Source location of the counterpart of the footnote at `characterLocation`
    /// — the definition for a reference, or the first reference for a definition
    /// — or `nil` when the location is not on a footnote or the counterpart is
    /// absent.
    public static func counterpartLocation(in source: String, characterLocation: Int) -> Int? {
        guard characterLocation >= 0 else { return nil }
        let document = MarkdownParser().parse(source)
        return counterpartLocation(in: document, source: source, characterLocation: characterLocation)
    }

    public static func counterpartLocation(
        in document: ParsedMarkdown,
        source: String,
        characterLocation: Int
    ) -> Int? {
        var history = History()
        return counterpartLocation(
            in: document,
            source: source,
            characterLocation: characterLocation,
            history: &history
        )
    }

    public static func counterpartLocation(
        in document: ParsedMarkdown,
        source: String,
        characterLocation: Int,
        history: inout History
    ) -> Int? {
        guard characterLocation >= 0 else { return nil }
        let ns = source as NSString

        // Reference under the caret → its definition.
        for span in document.spans {
            if case let .footnoteReference(label) = span.kind,
               NSLocationInRange(characterLocation, span.sourceRange) {
                guard let definition = definitionLocation(forLabel: label, in: document, source: ns) else { return nil }
                history.follow(label: label, range: span.sourceRange)
                return definition
            }
        }

        // Definition under the caret → its initiating reference, if retained.
        for block in document.blocks {
            guard case .footnoteDefinition = block.kind,
                  let markerRange = block.markupRange,
                  NSLocationInRange(characterLocation, markerRange),
                  let label = definitionLabel(of: block, source: ns) else {
                continue
            }
            if let range = history.returnRange(for: label),
               document.spans
                   .contains(where: { $0.sourceRange == range && $0.kind == .footnoteReference(label: label) }) {
                return range.location
            }
            return referenceLocation(forLabel: label, in: document)
        }
        return nil
    }

    private static func definitionLocation(
        forLabel label: String,
        in document: ParsedMarkdown,
        source: NSString
    ) -> Int? {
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

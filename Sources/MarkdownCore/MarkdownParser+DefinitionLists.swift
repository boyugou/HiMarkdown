import Foundation

extension MarkdownParser {
    /// Classifies a single line as a pandoc-style definition description:
    /// `^ {0,3}: ` followed by definition text. Indentation is capped at 3
    /// columns so a `:` led line indented 4+ columns stays an indented code
    /// block. A bare `:` with no following space and content is rejected
    /// (returns `nil`), leaving the line a paragraph.
    ///
    /// `markupRange` covers the indent, the `:` marker, and the single
    /// separating space; `contentRange` is the definition text that follows.
    /// The marker is source-preserved and concealed via attributes by the
    /// renderer, never stripped from storage.
    func parseDefinitionDescription(line: String, lineRange: NSRange) -> MarkdownBlock? {
        let indentationLength = leadingMarkdownIndentLength(in: line)
        guard indentationLength <= 3 else { return nil }
        let markerIndex = line.index(line.startIndex, offsetBy: indentationLength)
        guard markerIndex < line.endIndex, line[markerIndex] == ":" else { return nil }
        let spaceIndex = line.index(after: markerIndex)
        // A bare `:` (or `:` immediately followed by non-space) is not a
        // description; only `: ` introduces one.
        guard spaceIndex < line.endIndex, isHorizontalWhitespace(line[spaceIndex]) else { return nil }
        let prefixLength = indentationLength + 2
        return MarkdownBlock(
            kind: .definitionDescription,
            sourceRange: lineRange,
            markupRange: NSRange(location: lineRange.location, length: min(prefixLength, lineRange.length)),
            contentRange: NSRange(
                location: lineRange.location + min(prefixLength, lineRange.length),
                length: max(0, lineRange.length - prefixLength)
            )
        )
    }

    /// Post-pass that resolves definition lists, mirroring `parseSetextHeadings`
    /// in that a block's kind depends on its neighbor.
    ///
    /// The per-line classifier already tags every `^ {0,3}: ` line as
    /// `.definitionDescription`. This pass walks the blocks and:
    ///
    /// - Promotes a `.paragraph` immediately followed by a description to a
    ///   `.definitionTerm` (markupRange nil, contentRange the whole line).
    /// - Demotes any description whose preceding block is not a term-eligible
    ///   paragraph (start of document, a blank line, a heading, a list item, or
    ///   a description that did not itself follow a term) back to a plain
    ///   `.paragraph`. This avoids orphan descriptions: a lone `: text` with no
    ///   term renders as ordinary prose, matching pandoc, which requires a term
    ///   line directly above the first definition.
    /// - Leaves the rows of a table alone.
    func parseDefinitionLists(
        from blocks: [MarkdownBlock], isTableRow: (NSRange) -> Bool
    ) -> [MarkdownBlock] {
        var result = blocks
        var index = 0

        while index < result.count {
            guard result[index].kind == .definitionDescription else {
                index += 1
                continue
            }

            let precededByTerm: Bool
            if index == 0 || isTableRow(result[index].sourceRange) || isTableRow(result[index - 1].sourceRange) {
                precededByTerm = false
            } else {
                let previous = result[index - 1]
                switch previous.kind {
                case .paragraph:
                    // Promote the paragraph to a term; it now heads this run.
                    result[index - 1] = MarkdownBlock(
                        kind: .definitionTerm,
                        sourceRange: previous.sourceRange,
                        markupRange: nil,
                        contentRange: previous.sourceRange
                    )
                    precededByTerm = true
                case .definitionTerm, .definitionDescription:
                    // A continuation of an established definition run.
                    precededByTerm = true
                default:
                    precededByTerm = false
                }
            }

            if !precededByTerm {
                result[index] = result[index].withoutDefinitionMarker
            }
            index += 1
        }

        return result
    }
}

extension MarkdownBlock {
    /// A definition as ordinary text. Other blocks do not change.
    var withoutDefinitionMarker: MarkdownBlock {
        guard kind == .definitionDescription else { return self }
        return MarkdownBlock(kind: .paragraph, sourceRange: sourceRange, markupRange: nil, contentRange: sourceRange)
    }
}

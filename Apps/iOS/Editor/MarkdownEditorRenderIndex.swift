import EditorKit
import Foundation
import MarkdownCore
import MarkdownRender

/// Presentation dependencies in the coordinates of one live parse.
struct MarkdownEditorRenderIndex {
    let blocks: [MarkdownBlock]
    let blockIndex: MarkdownSourceRangeIndex
    let spanIndex: MarkdownSourceRangeIndex
    let multiLineSpans: [NSRange]
    let contentsRanges: [NSRange]
    let footnoteBodies: [String: String]
    let source: NSString

    init(_ parsed: MarkdownParseState, previous: MarkdownEditorRenderIndex?, window: MarkdownIncrementalWindow?) {
        blocks = parsed.sourceOrderedBlocks
        blockIndex = MarkdownSourceRangeIndex(sourceOrderedRanges: blocks.map(\.sourceRange))
        spanIndex = MarkdownSourceRangeIndex(sourceOrderedRanges: parsed.sourceOrderedSpans.map(\.sourceRange))
        if let previous, let window, let spliced = Self.splicedMultiLineSpans(
            parsed,
            prior: previous.multiLineSpans,
            window: window
        ) {
            multiLineSpans = spliced
        } else {
            multiLineSpans = parsed.multiLineSpanRanges
        }
        var contents: [NSRange] = []
        var containsFootnotes = false
        for block in blocks {
            switch block.kind {
            case .tableOfContents: contents.append(block.sourceRange)
            case .footnoteDefinition: containsFootnotes = true
            default: break
            }
        }
        contentsRanges = contents
        // Footnote tooltips can draw their text from indented continuations well
        // beyond the definition line, including across intervening blank lines.
        footnoteBodies = containsFootnotes ? MarkdownFootnoteIndex.definitionsByLabel(in: parsed.document) : [:]
        source = parsed.document.source as NSString
    }

    /// Only a successful primary and nested parse splice guarantees clean seams.
    /// Source offsets after that slice shift by the edit's net UTF-16 length.
    private static func splicedMultiLineSpans(
        _ parsed: MarkdownParseState,
        prior: [NSRange],
        window: MarkdownIncrementalWindow
    ) -> [NSRange]? {
        var slices: [[MarkdownSpan]] = []
        for spans in [parsed.sourceOrderedSpans, parsed.sourceOrderedNestedEmphasis, parsed.sourceOrderedNestedLinks] {
            guard let slice = MarkdownDerivedRangeSplice.windowSlice(
                spans,
                window: window.safeRange,
                range: { $0.sourceRange }
            ) else {
                return nil
            }
            slices.append(slice)
        }
        let local = MarkdownParseState.multiLineSpanRanges(spanGroups: slices, source: parsed.document.source)
        return MarkdownDerivedRangeSplice.splice(
            prior: prior,
            windowRanges: local,
            window: window.safeRange,
            lengthDelta: window.lengthDelta,
            coalesce: false
        )
    }

    var planningState: MarkdownEditTracker.ParsedState {
        .init(
            sourceOrderedBlocks: blocks,
            sourceLength: source.length,
            multiLineSpanRanges: multiLineSpans,
            sourceOrderedBlockIndex: blockIndex
        )
    }

    /// Crossing a soft break, a fence, or a grid can reveal multiple paragraphs at once.
    /// A quote run can itself contain a table or code panel spanning its component blocks.
    func presentationRange(for range: NSRange) -> NSRange {
        let probe = range.clamped(to: NSRange(location: 0, length: source.length))
        var result = source.paragraphRange(for: probe)
        var coveredThrough = -1
        for i in blockIndex.candidateIndices(touching: probe) where i > coveredThrough {
            let block = blocks[i]
            guard NSMaxRange(block.sourceRange) >= probe.location else { continue }
            var lower = i
            var upper = i
            if block.kind == .quote || block.kind.isTableRowKind {
                func sameRun(_ kind: MarkdownBlock.Kind) -> Bool {
                    block.kind == .quote ? kind == .quote : kind.isTableRowKind
                }
                while lower > 0, sameRun(blocks[lower - 1].kind) { lower -= 1 }
                while upper + 1 < blocks.count, sameRun(blocks[upper + 1].kind) { upper += 1 }
                coveredThrough = upper
            }
            result = NSUnionRange(result, NSUnionRange(blocks[lower].sourceRange, blocks[upper].sourceRange))
        }
        for span in multiLineSpans where span.location <= NSMaxRange(probe) && NSMaxRange(span) >= probe.location {
            result = NSUnionRange(result, span)
        }
        return source.paragraphRange(for: result)
    }

    /// Inspect both generations. Removing a definition, quote opener or list marker can
    /// change the styling of text that no longer belongs to the construct after the edit.
    func editRange(for slice: NSRange) -> NSRange? {
        for i in blockIndex.candidateIndices(touching: slice) {
            let block = blocks[i]
            guard NSMaxRange(block.sourceRange) >= slice.location else { continue }
            switch block.kind {
            case .referenceDefinition, .footnoteDefinition, .frontMatter, .mathBlock:
                return nil
            default:
                break
            }
        }
        // Neighbor paragraphs can gain or lose a separator gap. A list's content indent
        // also propagates across blank lines and indented continuations after the slice.
        let start = max(0, slice.location - 1)
        var end = min(source.length, NSMaxRange(slice) + 1)
        end = NSMaxRange(source.paragraphRange(for: NSRange(location: start, length: end - start)))
        while end < source.length {
            switch source.character(at: end) {
            case 0x20, 0x09, 0x0d, 0x0a:
                end = NSMaxRange(source.paragraphRange(for: NSRange(location: end, length: 0)))
            default:
                return editPresentationRange(for: NSRange(location: start, length: end - start))
            }
        }
        return editPresentationRange(for: NSRange(location: start, length: end - start))
    }

    /// The presentation range of an edit, with the lines whose direction the edit can change.
    private func editPresentationRange(for lines: NSRange) -> NSRange {
        let text = MarkdownRenderRange.linesSharingDirection(withEditOf: lines, orderedBlocks: blocks, source: source)
        let isDirected = EditorRenderSettings.default.isRightToLeftInterface
            || MarkdownWritingDirection.containsRightToLeftText(source, in: text)
        return presentationRange(for: isDirected ? text : lines)
    }

    static func merged(_ ranges: [NSRange]) -> [NSRange] {
        var result: [NSRange] = []
        for range in ranges.sorted(by: { $0.location < $1.location }) {
            if let last = result.last, NSMaxRange(last) >= range.location {
                result[result.count - 1] = NSUnionRange(last, range)
            } else {
                result.append(range)
            }
        }
        return result
    }
}

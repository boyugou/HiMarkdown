import Foundation

extension MarkdownParser {
    /// An indented code block cannot interrupt a paragraph: a line indented four
    /// or more columns directly under paragraph text, or under a list item's
    /// text, continues that text. The per-line classifier sees one line at a
    /// time, so this pass demotes such lines to paragraph lines once their
    /// predecessor is known. A blank line, heading, thematic break, or any other
    /// block above leaves the indented line as code.
    func demoteIndentedLinesContinuingParagraphs(_ lineBlocks: inout [MarkdownBlock]) {
        var predecessorHoldsParagraphText = false
        for index in lineBlocks.indices {
            switch lineBlocks[index].kind {
            case .indentedCodeBlock where predecessorHoldsParagraphText:
                let range = lineBlocks[index].sourceRange
                lineBlocks[index] = MarkdownBlock(
                    kind: .paragraph, sourceRange: range, markupRange: nil, contentRange: range
                )
            case .paragraph, .unorderedListItem, .orderedListItem, .taskListItem:
                predecessorHoldsParagraphText = true
            default:
                predecessorHoldsParagraphText = false
            }
        }
    }
}

import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Renders a fenced code block written inside a callout as a code panel. A callout is one
    /// block, so its body lines are styled as the lines of a quote.
    func styleAlertBodyFencedCode(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        restrictedTo: NSRange?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) {
        let ns = document.source as NSString
        for block in sourceOrderedBlocks ?? document.blocks {
            guard case .alert = block.kind else { continue }
            let content = NSIntersectionRange(block.contentRange, NSRange(location: 0, length: ns.length))
            let renderedBody = restrictedTo.map { NSIntersectionRange(content, $0) } ?? content
            guard renderedBody.length > 0,
                  ns.rangeOfCharacter(from: CharacterSet(charactersIn: "`~"), range: content).location != NSNotFound
            else { continue }

            let bodyLines = MarkdownQuotedCodeFence.alertBodyRows(in: content, source: ns)
            styleQuotedFencedCodeRuns(
                to: attributed,
                orderedBlocks: bodyLines,
                source: document.source,
                restrictedTo: restrictedTo
            )
        }
    }
}

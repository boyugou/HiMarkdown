import PlatformKit
import MarkdownCore

public extension MarkdownAttributeRenderer {
    /// Renders a fenced code block written inside an alert callout as a code panel.
    ///
    /// The whole callout is a single `.alert` block, so its body ` ``` … ``` `
    /// parses as one multi-line inline-code span (ragged per-line backgrounds,
    /// `>` markers re-exposed). This pass runs AFTER `applyInlineStyles`, so it
    /// wins over that span: it rebuilds the callout body as synthetic `> …` quote
    /// lines and reuses `styleQuotedFencedCodeRuns` to draw a real panel and
    /// conceal the fences, then re-conceals the `>` markers on every body line.
    /// Only concealed (callout-rendered) alerts are touched.
    func styleAlertBodyFencedCode(
        to attributed: NSMutableAttributedString,
        document: ParsedMarkdown,
        visibilityPolicy: MarkupVisibilityPolicy,
        restrictedTo: NSRange?,
        sourceOrderedBlocks: [MarkdownBlock]?
    ) {
        let ns = document.source as NSString
        for block in sourceOrderedBlocks ?? document.blocks {
            guard case .alert = block.kind,
                  visibilityPolicy.visibility(for: block) == .concealed else { continue }
            if let restrictedTo, !MarkdownRenderRange.intersects(block.sourceRange, restrictedTo) { continue }
            let content = NSIntersectionRange(block.contentRange, NSRange(location: 0, length: ns.length))
            guard content.length > 0,
                  ns.rangeOfCharacter(from: CharacterSet(charactersIn: "`~"), range: content).location != NSNotFound else { continue }

            let bodyLines = MarkdownQuotedCodeFence.alertBodyRows(in: content, source: ns)
            styleQuotedFencedCodeRuns(to: attributed, orderedBlocks: bodyLines, source: document.source, restrictedTo: restrictedTo)
            reconcealAlertBodyQuoteMarkers(in: attributed, content: content, source: ns)
        }
    }

    /// Re-hides the `>` marker on each callout body line (the inline-code span
    /// re-exposed the markers on the code lines).
    private func reconcealAlertBodyQuoteMarkers(in attributed: NSMutableAttributedString, content: NSRange, source ns: NSString) {
        let collapse: [NSAttributedString.Key: Any] = [
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: MarkdownAttributeRenderer.concealedMarkupFontSize)
        ]
        var loc = content.location
        let end = NSMaxRange(content)
        while loc < end {
            let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
            var index = lineRange.location
            while index < NSMaxRange(lineRange), index < end, ns.character(at: index) == 0x20 { index += 1 }
            if index < end, ns.character(at: index) == 0x3E { // `>`
                let markerLength = (index + 1 < end && ns.character(at: index + 1) == 0x20) ? 2 : 1
                attributed.addAttributes(collapse, range: NSRange(location: index, length: markerLength))
            }
            loc = NSMaxRange(lineRange)
        }
    }
}

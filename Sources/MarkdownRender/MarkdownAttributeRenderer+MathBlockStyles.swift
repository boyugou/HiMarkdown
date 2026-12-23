import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func applyMathBlockDelimiterStyle(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        visibilityPolicy: MarkupVisibilityPolicy,
        activeMathRanges: [NSRange],
        mathPreviewByConstructStart: [Int: (formula: MathFormula, drawSize: CGSize)],
        isUnclosedOpener: Bool = false
    ) {
        // When the math construct is rendered (caret outside it), hide the
        // `$$` fence entirely; the rendered image stands alone. Reveal it
        // whenever the caret is inside its construct, not just on the fence
        // line, so the edit-above / preview-below surface stays coherent.
        // The opener of an UNCLOSED block always reveals: its block renders
        // as visible source (see `applyMathBlockStyle`), and collapsing the
        // stray `$$` would hide the very characters that explain why.
        let probe = NSRange(
            location: max(0, block.sourceRange.location - 1),
            length: block.sourceRange.length + 2
        )
        let enclosingConstruct = activeMathRanges.first {
            NSLocationInRange(block.sourceRange.location, $0)
        }

        if isUnclosedOpener || enclosingConstruct != nil || visibilityPolicy.isRangeActive(probe) {
            let preview = closingFencePreview(
                for: block,
                enclosingConstruct: enclosingConstruct,
                mathPreviewByConstructStart: mathPreviewByConstructStart
            )
            attributed.addAttributes(
                mathBlockFenceAttributes(preview: preview),
                range: mathFenceParagraphRange(for: block.sourceRange, in: attributed.string)
            )
        } else {
            attributed.addAttributes(collapsedMathFenceAttributes(), range: block.sourceRange)
        }
    }

    func applyMathBlockStyle(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        source: String,
        visibilityPolicy: MarkupVisibilityPolicy,
        preview: (formula: MathFormula, drawSize: CGSize)?,
        equationNumber: Int,
        width: CGFloat = 0,
        leadingInset: CGFloat = 0
    ) {
        attributed.addAttributes(mathBlockAttributes(), range: block.sourceRange)
        styleBlockMarkup(in: attributed, block: block, visibilityPolicy: visibilityPolicy)

        // An unclosed block (no trailing `$$`) parses to the end of the
        // document. Concealing it the way a closed block conceals would hide
        // everything below a stray `$$` — paste a lone `$$` and the rest of
        // the document vanishes. Render it as visible source instead;
        // concealment stays reserved for blocks with a real closing fence.
        if visibilityPolicy.isDisplayMathEditing(block.sourceRange) || block.trailingMarkupRange == nil {
            // Active block: keep the editable source visible. Its rendered
            // preview is attached to the closing fence and the whole source
            // construct shares one rounded panel.
            applyActiveBlockMathPreviewIfNeeded(to: attributed, block: block, preview: preview)
            attributed.addAttribute(
                .hiMarkdownCodeBlock,
                value: codeBlockBackground(
                    blockOriginID: block.sourceRange.location, language: "Math", leadingInset: leadingInset,
                    verticalPadding: Self.mathPanelPadding
                ),
                range: mathBlockPanelRange(for: block, in: attributed.string)
            )
        } else {
            applyBlockMathAttachmentIfNeeded(
                to: attributed,
                block: block,
                source: source,
                width: width,
                equationNumber: equationNumber
            )
        }
    }

    /// The panel of a formula that is being edited keeps its padding free above the first line and
    /// below the last one. With a preview, the space for it below the last line contains the padding.
    internal func applyMathPanelPadding(to attributed: NSMutableAttributedString, block: MarkdownBlock) {
        let source = attributed.string as NSString
        let panel = mathBlockPanelRange(for: block, in: attributed.string)
        guard panel.length > 0,
              attributed.attribute(.hiMarkdownCodeBlock, at: panel.location, effectiveRange: nil) != nil else { return }
        attributed.addParagraphSpace(
            before: Self.mathPanelPadding, in: source.lineRange(for: NSRange(location: panel.location, length: 0))
        )
        let last = source.lineRange(for: NSRange(location: NSMaxRange(panel) - 1, length: 0))
        if attributed.attribute(.hiMarkdownMathPreview, at: last.location, effectiveRange: nil) == nil {
            attributed.addParagraphSpace(after: Self.mathPanelPadding, in: last)
        }
    }

    private static var mathPanelPadding: CGFloat { 16 }

    /// Opening `$$` line locations of math blocks with no closing fence. Their
    /// blocks render as visible source (see `applyMathBlockStyle`), so their
    /// fences must reveal too; the delimiter styling pass only sees the fence
    /// line and cannot tell open from closed on its own.
    func unclosedMathBlockOpenerLocations(in blocks: [MarkdownBlock]) -> Set<Int> {
        Set(blocks.compactMap { block -> Int? in
            guard block.kind == .mathBlock, block.trailingMarkupRange == nil else { return nil }
            return block.markupRange?.location
        })
    }

    private func closingFencePreview(
        for block: MarkdownBlock,
        enclosingConstruct: NSRange?,
        mathPreviewByConstructStart: [Int: (formula: MathFormula, drawSize: CGSize)]
    ) -> (formula: MathFormula, drawSize: CGSize)? {
        guard let construct = enclosingConstruct,
              block.sourceRange.location > construct.location else {
            return nil
        }
        return mathPreviewByConstructStart[construct.location]
    }

    private func collapsedMathFenceAttributes() -> [NSAttributedString.Key: Any] {
        let collapsed = NSMutableParagraphStyle()
        collapsed.maximumLineHeight = 0.01
        collapsed.minimumLineHeight = 0.01
        return [
            .foregroundColor: PlatformColor.clear,
            .font: PlatformFont.systemFont(ofSize: 0.1),
            .paragraphStyle: collapsed
        ]
    }
}

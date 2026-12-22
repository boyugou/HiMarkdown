import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    func applyActiveBlockMathPreviewIfNeeded(
        to attributed: NSMutableAttributedString,
        block: MarkdownBlock,
        preview: (formula: MathFormula, drawSize: CGSize)?
    ) {
        let fenceAttributes = mathBlockFenceAttributes()
        if let opening = block.markupRange {
            attributed.addAttributes(
                fenceAttributes,
                range: mathFenceParagraphRange(for: opening, in: attributed.string)
            )
            // When the host does not draw the fence glyph (iOS), leave the `$$`
            // as visible source instead of concealing it behind an unpainted
            // glyph, which would render as an empty delimiter line.
            if drawsActiveMathBlockPreview {
                applyActiveMathFenceGlyph(
                    to: attributed,
                    range: opening,
                    blockOriginID: block.sourceRange.location,
                    role: .opening
                )
            }
        }
        guard let closing = block.trailingMarkupRange else { return }
        attributed.addAttributes(
            mathBlockFenceAttributes(preview: preview),
            range: mathFenceParagraphRange(for: closing, in: attributed.string)
        )
        if drawsActiveMathBlockPreview {
            applyActiveMathFenceGlyph(
                to: attributed,
                range: closing,
                blockOriginID: block.sourceRange.location,
                role: .closing
            )
        }
    }

    func activeMathPreviewMap(
        blocks: [MarkdownBlock],
        source: String,
        activeRanges: [NSRange],
        width: CGFloat
    ) -> [Int: (formula: MathFormula, drawSize: CGSize)] {
        // No preview-below host (iOS): reserve no gap below the closing fence.
        guard drawsActiveMathBlockPreview, !activeRanges.isEmpty else { return [:] }
        var previews: [Int: (formula: MathFormula, drawSize: CGSize)] = [:]
        for block in blocks where block.kind == .mathBlock {
            guard activeRanges.contains(where: { $0 == block.sourceRange }),
                  let preview = renderedMathPreview(for: block, source: source) else { continue }
            previews[block.sourceRange.location] = (
                preview.formula,
                activeDiagramPreviewSize(preview.drawSize, columnWidth: width)
            )
        }
        return previews
    }

    internal func activeDiagramPreviewSize(_ naturalSize: CGSize, columnWidth: CGFloat) -> CGSize {
        let availableWidth = columnWidth > 0
            ? max(1, columnWidth - 2 * MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset)
            : 680
        let width = min(680, availableWidth, naturalSize.width)
        return CGSize(width: width, height: naturalSize.height * (width / naturalSize.width))
    }

    func mathBlockFenceAttributes(preview: (formula: MathFormula, drawSize: CGSize)? = nil)
        -> [NSAttributedString.Key: Any] {
        let paragraph = mathBlockSourceParagraphStyle()
        var attributes: [NSAttributedString.Key: Any] = [
            .font: mathSourceFont(),
            .foregroundColor: settings.palette.color(.secondaryText),
            .paragraphStyle: paragraph
        ]
        if let preview {
            // Reserve room below the closing `$$` line for the rendered preview.
            // The preview is drawn (see `drawMathPreviews`) below the math source
            // PANEL, not the bare fence line, so the gap must clear the chrome that
            // sits between the fence line's bottom and the preview image's top:
            // the panel's bottom pad (16) + the separator offset (8) + the image's
            // top gap (10) = 34pt, plus a comfortable bottom margin so the preview
            // does not crowd the following paragraph. Reserving only the image
            // height left the image overrunning into the next block.
            let previewChrome: CGFloat = 34
            let previewBottomMargin: CGFloat = 16
            paragraph.paragraphSpacing = preview.drawSize.height + previewChrome + previewBottomMargin
            attributes[.hiMarkdownMathPreview] = MarkdownMathPreviewGlyph(
                artwork: .formula(preview.formula),
                drawSize: preview.drawSize
            )
        }
        return attributes
    }

    private func applyActiveMathFenceGlyph(
        to attributed: NSMutableAttributedString,
        range: NSRange,
        blockOriginID: Int,
        role: MarkdownMathFenceGlyph.Role
    ) {
        guard range.location != NSNotFound,
              range.length > 0,
              NSMaxRange(range) <= attributed.length else { return }
        let font = mathSourceFont()
        attributed.addAttributes([
            .foregroundColor: PlatformColor.clear,
            .font: font,
            .hiMarkdownMathFenceGlyph: MarkdownMathFenceGlyph(
                blockOriginID: blockOriginID,
                role: role,
                font: font,
                color: settings.palette.color(.secondaryText)
            )
        ], range: range)
    }

    func mathFenceParagraphRange(for range: NSRange, in source: String) -> NSRange {
        let full = NSRange(location: 0, length: (source as NSString).length)
        guard range.location != NSNotFound,
              range.location >= 0,
              range.location < NSMaxRange(full) else {
            return NSIntersectionRange(range, full)
        }
        return NSIntersectionRange(
            (source as NSString).lineRange(for: NSRange(location: range.location, length: 0)),
            full
        )
    }

    func mathBlockPanelRange(for block: MarkdownBlock, in source: String) -> NSRange {
        let full = NSRange(location: 0, length: (source as NSString).length)
        var range = NSIntersectionRange(block.sourceRange, full)
        if let opening = block.markupRange {
            range = NSUnionRange(range, mathFenceParagraphRange(for: opening, in: source))
        }
        if let closing = block.trailingMarkupRange {
            range = NSUnionRange(range, mathFenceParagraphRange(for: closing, in: source))
        }
        return NSIntersectionRange(range, full)
    }

    func mathBlockSourceParagraphStyle() -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.12
        paragraph.paragraphSpacing = 5
        paragraph.lineBreakMode = settings.wrapsCodeBlockLines ? .byCharWrapping : .byClipping
        paragraph.alignment = .left
        paragraph.headIndent = MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        paragraph.firstLineHeadIndent = MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        paragraph.tailIndent = -MarkdownCodeBlockMetrics.activeMathSourceHorizontalInset
        return paragraph
    }
}

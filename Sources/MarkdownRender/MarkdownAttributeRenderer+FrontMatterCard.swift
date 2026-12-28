import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// Renders a YAML/TOML front-matter block as a metadata card: the key/value
    /// lines are inset from the card edges (so a long `description:` wraps inside
    /// the card instead of running to the panel border), and the `---` / `+++`
    /// delimiter lines are concealed — the card's tint and boundary already signal
    /// "metadata", so the literal fences read as noise. Source fidelity preserved:
    /// only attributes are added; the fences stay in the source for Source Mode.
    func styleFrontMatterCard(to attributed: NSMutableAttributedString, block: MarkdownBlock, source: String) {
        let range = NSIntersectionRange(block.sourceRange, NSRange(location: 0, length: attributed.length))
        guard range.length > 0 else { return }

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15
        paragraph.firstLineHeadIndent = metrics.codeInset
        paragraph.headIndent = metrics.codeInset
        paragraph.tailIndent = -metrics.codeInset
        attributed.addAttributes([
            .font: codeFont(ofSize: CGFloat(settings.bodyFontSize) - 4),
            .foregroundColor: metadataBlockTextColor,
            .paragraphStyle: paragraph
        ], range: range)
        attributed.addAttribute(
            .hiMarkdownCodeBlock,
            value: metadataPanelBackground(blockOriginID: block.sourceRange.location),
            range: range
        )

        concealFrontMatterDelimiters(in: attributed, blockRange: range, source: source)
        let ns = source as NSString
        attributed.addParagraphSpace(
            before: codeTopPadding, in: ns.lineRange(for: NSRange(location: range.location, length: 0))
        )
        attributed.addParagraphSpace(
            after: codeBottomPadding, in: ns.lineRange(for: NSRange(location: NSMaxRange(range) - 1, length: 0))
        )
    }

    /// Collapses the opening and closing `---` / `+++` lines of a front-matter
    /// block to near-zero height and clear color.
    private func concealFrontMatterDelimiters(
        in attributed: NSMutableAttributedString,
        blockRange: NSRange,
        source: String
    ) {
        let ns = source as NSString
        let first = ns.lineRange(for: NSRange(location: blockRange.location, length: 0))
        let last = ns.lineRange(for: NSRange(location: max(blockRange.location, NSMaxRange(blockRange) - 1), length: 0))
        for line in (first.location == last.location ? [first] : [first, last]) {
            let clamped = NSIntersectionRange(line, NSRange(location: 0, length: attributed.length))
            guard clamped.length > 0 else { continue }
            let collapsed = NSMutableParagraphStyle()
            collapsed.maximumLineHeight = 0.01
            collapsed.minimumLineHeight = 0.01
            attributed.addAttributes([
                .foregroundColor: PlatformColor.clear,
                .font: PlatformFont.systemFont(ofSize: 0.1),
                .paragraphStyle: collapsed
            ], range: clamped)
        }
    }
}

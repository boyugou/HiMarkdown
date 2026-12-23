import MarkdownCore
import MarkdownRender
import PlatformKit
import UIKit

/// What the page draws behind its text: the panels of code, quotes and callouts, and horizontal
/// rules. The Mac editor takes the same places from `MarkdownPageDecorations`.
extension MarkdownTextView {
    private var pageMetrics: MarkdownPageMetrics { MarkdownPageMetrics(bodySize: bodyFontSize) }

    var pageDecorations: MarkdownPageDecorations? {
        MarkdownPageDecorations(
            layoutManager: layoutManager, container: textContainer,
            origin: CGPoint(x: textContainerInset.left, y: textContainerInset.top), metrics: pageMetrics
        )
    }

    // MARK: - Quotes and callouts

    func quoteDecorations(in rect: CGRect) -> MarkdownPageDecorations.Quotes {
        let visible = overlayCharacterRange(in: rect)
        guard visible.length > 0 else { return MarkdownPageDecorations.Quotes() }
        return pageDecorations?.quotes(in: renderedBlocks, touching: visible) ?? MarkdownPageDecorations.Quotes()
    }

    func drawQuotesAndCallouts(in rect: CGRect) {
        let quotes = quoteDecorations(in: rect)
        for callout in quotes.callouts where callout.panel.intersects(rect) {
            let accent = MarkdownAttributeRenderer.alertAccent(
                for: callout.kind, prefersDark: palette.theme.prefersDarkAppearance
            )
            let shape = UIBezierPath(roundedRect: callout.panel, cornerRadius: CornerRadius.control)
            accent.withAlphaComponent(ThemePalette.calloutFillAlpha).setFill()
            shape.fill()
            guard let context = UIGraphicsGetCurrentContext() else { continue }
            context.saveGState()
            shape.addClip()
            accent.setFill()
            UIBezierPath(rect: callout.bar).fill()
            context.restoreGState()
        }
        palette.quoteBar.setFill()
        for bar in quotes.bars where bar.rect.intersects(rect) {
            UIBezierPath(roundedRect: bar.rect, cornerRadius: CornerRadius.bar).fill()
        }
    }

    // MARK: - Rules

    func drawThematicBreaks(in rect: CGRect) {
        guard let decorations = pageDecorations else { return }
        palette.pageRule.setFill()
        enumerateOverlay(.hiMarkdownThematicBreakLine, in: rect) { _, line in
            guard let rule = decorations.rule(at: line), rule.intersects(rect) else { return }
            UIBezierPath(rect: rule).fill()
        }
    }

    // MARK: - Code

    func drawCodeBlockPanels(in rect: CGRect) {
        for panel in codePanels(in: rect) where panel.rect.insetBy(dx: -1, dy: -1).intersects(rect) {
            let path = UIBezierPath(roundedRect: panel.rect, cornerRadius: CornerRadius.panel)
            panel.style.fill.setFill()
            path.fill()
            panel.style.border.setStroke()
            path.lineWidth = 1
            path.stroke()
            drawCodeLanguageLabel(panel.style.language, color: panel.style.labelColor, in: panel.rect)
        }
    }

    func codePanels(in rect: CGRect) -> [MarkdownPageDecorations.CodePanel] {
        // The code of a panel that crosses the edge is all taken in, so that its corners and its
        // label stay in place while it scrolls.
        var range = overlayCharacterRange(in: rect)
        enumerateOverlay(.hiMarkdownCodeBlock, in: rect) { _, run in range = NSUnionRange(range, run) }
        return range.length > 0 ? pageDecorations?.codePanels(in: range) ?? [] : []
    }

    /// Draws the language of a fenced block as a small label at the bottom of its panel.
    /// A label that is too wide for a narrow panel is left out.
    private func drawCodeLanguageLabel(_ language: String?, color: UIColor, in panel: CGRect) {
        guard let label = MarkdownCodeLanguageLabelLayout.labelText(for: language),
              let frame = MarkdownCodeLanguageLabelLayout.frame(for: language, in: panel, bodyFontSize: bodyFontSize)
        else { return }
        (label as NSString).draw(
            at: frame.origin,
            withAttributes: MarkdownCodeLanguageLabelLayout.attributes(color: color, bodyFontSize: bodyFontSize)
        )
    }
}

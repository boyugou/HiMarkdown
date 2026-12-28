import MarkdownCore
import PlatformKit

public extension MarkdownAttributeRenderer {
    /// The rule is drawn through the middle of a line as high as the caret. It keeps its place
    /// while the caret is on it and while text is typed there.
    func applyThematicBreakStyle(to attributed: NSMutableAttributedString, block: MarkdownBlock) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = metrics.bodySize
        paragraph.maximumLineHeight = metrics.bodySize
        attributed.addAttributes([
            .paragraphStyle: paragraph,
            .foregroundColor: PlatformColor.clear,
            .hiMarkdownGeneratedBlockLine: true,
            .hiMarkdownThematicBreakLine: true,
            .hiMarkdownFrozenBlockMarkup: true
        ], range: block.sourceRange)
    }

    /// The style every line of running text starts from. It brings no space above or below: see
    /// `applyPageRhythm`.
    func bodyParagraphStyle() -> NSMutableParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = CGFloat(settings.lineHeightMultiple)
        // Letters of another script can be much taller. They do not push the lines apart.
        paragraph.maximumLineHeight = metrics.bodySize * max(1.65, 1.3 * CGFloat(settings.lineHeightMultiple))
        return paragraph
    }

    func headingFontSize(forLevel level: Int) -> CGFloat {
        MarkdownHeadingScale.fontSize(forLevel: level, bodyFontSize: settings.bodyFontSize)
    }

    func metadataBlockAttributes() -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineHeightMultiple = 1.15

        return [
            // Use the theme's code font and scale with the body size (== 13 at the
            // default 17) instead of a fixed system mono, so front matter stays in
            // the theme's typographic key and grows when the editor is zoomed.
            .font: codeFont(ofSize: CGFloat(settings.bodyFontSize) - 4),
            .foregroundColor: metadataBlockTextColor,
            .paragraphStyle: paragraph
        ]
    }

    var metadataBlockTextColor: PlatformColor {
        settings.palette.color(.secondaryText)
    }

    /// A subtle rounded "card" background for a front-matter metadata block. Drawn
    /// by the same panel renderer as code blocks (via `.hiMarkdownCodeBlock`), but
    /// with a fainter neutral tint and no language label, so the document's
    /// metadata reads as a distinct card set apart from the body rather than as a
    /// run of dimmed prose.
    func metadataPanelBackground(blockOriginID: Int) -> MarkdownCodeBlockBackground {
        MarkdownCodeBlockBackground(
            fill: settings.palette.color(.secondaryText).withAlphaComponent(0.06),
            border: settings.palette.color(.secondaryText).withAlphaComponent(0.18),
            labelColor: settings.palette.color(.secondaryText),
            blockOriginID: blockOriginID,
            language: nil,
            topPadding: codeTopPadding,
            bottomPadding: codeBottomPadding
        )
    }

    /// The icon and the title of a callout. On a light page they are darker than its bar, because
    /// text needs more contrast than an area. Every theme's page gives them at least 4.5:1.
    static func alertTitleColor(for kind: MarkdownBlock.AlertKind, prefersDark: Bool?) -> PlatformColor {
        func light() -> PlatformColor {
            let hex = switch kind {
            case .note: "#2263A8"
            case .tip: "#02713A"
            case .important: "#7545C8"
            case .warning: "#805C04"
            case .caution: "#B62E21"
            }
            return ThemeColor.color(fromHex: hex) ?? .systemBlue
        }
        switch prefersDark {
        case true?: return alertAccent(for: kind, prefersDark: true)
        case false?: return light()
        case nil: return PlatformColor.dynamic { $0 ? alertAccent(for: kind, prefersDark: true) : light() }
        }
    }

    /// Theme-appearance-aware accent for an alert callout (the left bar + tint).
    /// Keeps the semantic hue per kind but uses tuned values rather than raw
    /// neon system colors: deeper on a light ground (so the bar and especially
    /// the warning amber clear contrast and don't clash with warm/desaturated
    /// themes like Sepia or Solstice), brighter on a dark ground. For an `auto`
    /// theme (`prefersDark == nil`) the color resolves dynamically per the live
    /// appearance.
    static func alertAccent(for kind: MarkdownBlock.AlertKind, prefersDark: Bool?) -> PlatformColor {
        func pick(_ dark: Bool) -> PlatformColor {
            let hex: String
            switch kind {
            case .note: hex = dark ? "#4C9DF0" : "#2F6FB5"
            case .tip: hex = dark ? "#43C06A" : "#2E8B52"
            case .important: hex = dark ? "#A98BFA" : "#7C4DD0"
            case .warning: hex = dark ? "#E3B341" : "#B8860B"
            case .caution: hex = dark ? "#F26D6D" : "#C0392B"
            }
            return ThemeColor.color(fromHex: hex) ?? .systemBlue
        }
        if let prefersDark {
            return pick(prefersDark)
        }
        return PlatformColor.dynamic { isDark in pick(isDark) }
    }
}

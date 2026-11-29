import PlatformKit
import MarkdownCore

public enum MarkdownCodeBlockMetrics {
    public static let panelHorizontalMargin: CGFloat = 4
    public static let sourceHorizontalInset: CGFloat = 18
    public static let activeMathSourceInnerInset: CGFloat = 32
    public static let activeMathFenceGlyphInset: CGFloat = activeMathSourceInnerInset
    public static let activeMathSourceHorizontalInset: CGFloat = panelHorizontalMargin + activeMathSourceInnerInset
}

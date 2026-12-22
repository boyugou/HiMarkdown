import CoreGraphics
import PlatformKit

enum OutlineSidebarPresentation {
    static let minWidth: CGFloat = 220
    static let idealWidth: CGFloat = 280
    static let maxWidth: CGFloat = 360
    static let headerHeight: CGFloat = 46
    static let filterVerticalPadding = Spacing.medium
    static let filterFieldHeight: CGFloat = 30
    static let filterFieldCornerRadius = CornerRadius.control
    static let rowVerticalPadding = Spacing.medium
    static let rowHorizontalPadding = Spacing.xLarge
    static let rowPlateHorizontalInset = Spacing.medium
    static let levelIndent = Spacing.large
    static let rowCornerRadius = CornerRadius.control
    static let rowLineLimit = 3
    static let activeScrollAnimationDuration = 0.18
    static let rowHoverAnimationDuration = 0.08
}

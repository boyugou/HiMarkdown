import CoreGraphics
import PlatformKit

enum OutlineSidebarPresentation {
    static let minWidth: CGFloat = 220
    static let idealWidth: CGFloat = 280
    static let maxWidth: CGFloat = 360
    static let filterFieldHeight: CGFloat = 28
    /// One line of 13 pt text with this padding makes a row of 26 pt, the
    /// height of a row in the sidebar on the other side.
    static let rowVerticalPadding: CGFloat = 5
    static let rowHorizontalPadding = Spacing.xLarge
    static let rowPlateHorizontalInset = Spacing.medium
    static let levelIndent = Spacing.large
    static let rowLineLimit = 2

    /// A short outline is read at a glance; a field above it only takes room.
    static func showsFilter(headingCount: Int) -> Bool { headingCount > 15 }
}

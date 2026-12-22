import CoreGraphics

/// Padding and gaps in the interface, shared by both apps and the share
/// extension. `script/static_checks.sh` refuses a number in their place.
/// A size that is not a gap, such as a column width or an icon, stays a number.
public enum Spacing {
    /// 2 pt: a title and the subtitle under it.
    public static let xxSmall: CGFloat = 2
    /// 4 pt: above and below the text of a compact row.
    public static let xSmall: CGFloat = 4
    /// 6 pt: an icon and its label, a field and its caption.
    public static let small: CGFloat = 6
    /// 8 pt: neighboring controls, and a selected row's text from the row's edge.
    public static let medium: CGFloat = 8
    /// 12 pt: groups within a panel.
    public static let large: CGFloat = 12
    /// 16 pt: the edge of a window, sidebar, sheet or popover.
    public static let xLarge: CGFloat = 16
    /// 24 pt: separate parts of a screen.
    public static let xxLarge: CGFloat = 24
    /// 32 pt: the sides of a screen with little on it.
    public static let xxxLarge: CGFloat = 32
}

/// Corner radii, on the same terms as `Spacing`.
public enum CornerRadius {
    /// 2 pt: thin bars and color swatches.
    public static let bar: CGFloat = 2
    /// 4 pt: marks around a few characters or a single field.
    public static let mark: CGFloat = 4
    /// 6 pt: selected rows and small controls.
    public static let control: CGFloat = 6
    /// 8 pt: panels within a page, such as a code block.
    public static let panel: CGFloat = 8
    /// 12 pt: cards and floating notices.
    public static let card: CGFloat = 12
}

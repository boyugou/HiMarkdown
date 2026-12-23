import CoreGraphics

/// Which side columns are shown beside the page. What a person chose is kept
/// apart from what fits, so that a column that gave way returns with the room.
struct SideColumns: Equatable {
    /// Below this width, lines get too short to read well.
    static let minimumPageWidth: CGFloat = 420
    static let minimumWindowWidth: CGFloat = 480
    static let minimumSidebarWidth: CGFloat = 200

    enum Column {
        case sidebar, outline
    }

    var windowWidth: CGFloat
    /// The widths the columns have when shown; a person can drag them.
    private(set) var sidebarWidth: CGFloat
    private(set) var outlineWidth: CGFloat
    var wantsSidebar: Bool
    var wantsOutline: Bool

    init(
        windowWidth: CGFloat = .infinity, sidebarWidth: CGFloat = 240,
        outlineWidth: CGFloat = OutlineSidebarPresentation.idealWidth,
        wantsSidebar: Bool = false, wantsOutline: Bool = false
    ) {
        self.windowWidth = windowWidth
        self.sidebarWidth = sidebarWidth
        self.outlineWidth = outlineWidth
        self.wantsSidebar = wantsSidebar
        self.wantsOutline = wantsOutline
    }

    /// Takes the width that a column was laid out with. A column that is
    /// closing passes through narrower widths; taking one of those for its
    /// width would make it seem to fit again and reopen it without end.
    mutating func measured(_ column: Column, width: CGFloat) {
        switch column {
        case .sidebar where width >= Self.minimumSidebarWidth: sidebarWidth = width
        case .outline where width >= OutlineSidebarPresentation.minWidth: outlineWidth = width
        default: break
        }
    }

    /// The outline gives way first, then the sidebar.
    var showsSidebar: Bool {
        wantsSidebar && sidebarWidth + Self.minimumPageWidth <= windowWidth
    }

    var showsOutline: Bool {
        wantsOutline && (wantsSidebar ? sidebarWidth : 0) + outlineWidth + Self.minimumPageWidth <= windowWidth
    }

    /// The window width that all chosen columns need.
    var neededWidth: CGFloat {
        Self.minimumPageWidth + (wantsSidebar ? sidebarWidth : 0) + (wantsOutline ? outlineWidth : 0)
    }

    /// When the window cannot grow, the column asked for takes the place of the
    /// other one.
    mutating func makeRoom(for column: Column) {
        guard neededWidth > windowWidth else { return }
        switch column {
        case .sidebar: wantsOutline = false
        case .outline: wantsSidebar = false
        }
    }

    /// The frame of a window that grows to `width` without leaving the screen,
    /// or nil when the screen is too narrow for that.
    static func frame(_ frame: CGRect, growingTo width: CGFloat, on screen: CGRect) -> CGRect? {
        guard width <= screen.width else { return nil }
        var grown = frame
        grown.size.width = max(width, frame.width)
        grown.origin.x = max(screen.minX, min(frame.minX, screen.maxX - grown.width))
        return grown
    }
}

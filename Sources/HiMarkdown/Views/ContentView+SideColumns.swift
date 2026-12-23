import SwiftUI

/// The sidebar and the outline of this window; see `SideColumns`.
extension ContentView {
    var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { sideColumns.showsSidebar ? .all : .detailOnly },
            set: { visibility in
                // The split view also reports the changes it was told to make.
                let isShown = visibility != .detailOnly
                if isShown != sideColumns.showsSidebar { chooseSidebar(isShown) }
            }
        )
    }

    var outlineVisibility: Binding<Bool> {
        Binding(
            get: { sideColumns.showsOutline },
            set: { isShown in
                guard isShown != sideColumns.showsOutline else { return }
                if isShown, outlineVisible {
                    // It was chosen before and gave way.
                    makeRoom(for: .outline)
                } else {
                    outlineVisible = isShown
                }
            }
        )
    }

    /// The person opened or closed the sidebar.
    func chooseSidebar(_ isShown: Bool) {
        hidesSidebarByChoice = !isShown
        if isShown { revealSidebar() } else { animatingColumns { sideColumns.wantsSidebar = false } }
    }

    func revealSidebar() {
        animatingColumns { sideColumns.wantsSidebar = true }
        makeRoom(for: .sidebar)
    }

    /// The sidebar is where the open documents are listed, so the second one
    /// brings it, unless the person has closed it.
    func autoShowSidebarIfMultipleDocuments() {
        if workspace.documents.count > 1, !hidesSidebarByChoice {
            animatingColumns { sideColumns.wantsSidebar = true }
        }
    }

    /// Settings, the View menu or another window changed the outline. Only the
    /// window in which it happened makes room for it.
    func outlineChoiceChanged() {
        guard !showsWelcome else { return }
        animatingColumns { sideColumns.wantsOutline = outlineVisible }
        if outlineVisible, hostingWindow.isCommandTargetWindow { makeRoom(for: .outline) }
    }

    /// Without an animation: the next width arrives before it would have ended,
    /// and the interrupted split view keeps a width in between.
    func windowWidthChanged(to width: CGFloat) {
        sideColumns.windowWidth = width
    }

    /// A column that was asked for appears at once: the window grows, or the
    /// other column closes when the screen has no more room.
    private func makeRoom(for column: SideColumns.Column) {
        let width = sideColumns.neededWidth
        guard width > sideColumns.windowWidth else { return }
        if let window = hostingWindow.window, !window.styleMask.contains(.fullScreen),
           let screen = window.screen?.visibleFrame,
           let frame = SideColumns.frame(window.frame, growingTo: width, on: screen) {
            window.setFrame(frame, display: true, animate: !Self.reducesMotion)
        } else {
            animatingColumns { sideColumns.makeRoom(for: column) }
            outlineVisible = sideColumns.wantsOutline
        }
    }

    private func animatingColumns(_ change: () -> Void) {
        withAnimation(Self.reducesMotion ? nil : .easeInOut(duration: 0.16), change)
    }

    private static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}

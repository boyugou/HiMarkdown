import AppKit
import SwiftUI

struct WindowCloseGuardView: NSViewRepresentable {
    let willClose: @MainActor () -> Void
    let shouldClose: @MainActor () -> Bool

    func makeCoordinator() -> WindowCloseGuardDelegate {
        WindowCloseGuardDelegate(willClose: willClose, shouldClose: shouldClose)
    }

    func makeNSView(context: Context) -> WindowCloseGuardNSView {
        let view = WindowCloseGuardNSView()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: WindowCloseGuardNSView, context: Context) {
        context.coordinator.willClose = willClose
        context.coordinator.shouldClose = shouldClose
        nsView.delegate = context.coordinator
        nsView.installDelegateIfNeeded()
    }
}

final class WindowCloseGuardNSView: NSView {
    weak var delegate: WindowCloseGuardDelegate?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        installDelegateIfNeeded()
    }

    func installDelegateIfNeeded() {
        guard let window, let delegate else {
            return
        }

        window.delegate = delegate
    }
}

@MainActor
final class WindowCloseGuardDelegate: NSObject, NSWindowDelegate {
    var willClose: @MainActor () -> Void
    var shouldClose: @MainActor () -> Bool

    init(willClose: @escaping @MainActor () -> Void = {}, shouldClose: @escaping @MainActor () -> Bool) {
        self.willClose = willClose
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        shouldClose()
    }

    func windowWillClose(_ notification: Notification) {
        willClose()
    }
}

private struct WindowCloseGuardModifier: ViewModifier {
    let willClose: @MainActor () -> Void
    let shouldClose: @MainActor () -> Bool

    func body(content: Content) -> some View {
        content.background(
            WindowCloseGuardView(willClose: willClose, shouldClose: shouldClose)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

extension View {
    func windowCloseGuard(
        willClose: @escaping @MainActor () -> Void,
        shouldClose: @escaping @MainActor () -> Bool
    ) -> some View {
        modifier(WindowCloseGuardModifier(willClose: willClose, shouldClose: shouldClose))
    }
}

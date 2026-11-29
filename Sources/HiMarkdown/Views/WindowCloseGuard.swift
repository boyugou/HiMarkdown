import AppKit
import SwiftUI

struct WindowCloseGuardView: NSViewRepresentable {
    let shouldClose: @MainActor () -> Bool

    func makeCoordinator() -> WindowCloseGuardDelegate {
        WindowCloseGuardDelegate(shouldClose: shouldClose)
    }

    func makeNSView(context: Context) -> WindowCloseGuardNSView {
        let view = WindowCloseGuardNSView()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: WindowCloseGuardNSView, context: Context) {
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
    var shouldClose: @MainActor () -> Bool

    init(shouldClose: @escaping @MainActor () -> Bool) {
        self.shouldClose = shouldClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        shouldClose()
    }
}

private struct WindowCloseGuardModifier: ViewModifier {
    let shouldClose: @MainActor () -> Bool

    func body(content: Content) -> some View {
        content.background(
            WindowCloseGuardView(shouldClose: shouldClose)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

extension View {
    func windowCloseGuard(shouldClose: @escaping @MainActor () -> Bool) -> some View {
        modifier(WindowCloseGuardModifier(shouldClose: shouldClose))
    }
}

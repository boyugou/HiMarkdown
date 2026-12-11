import AppKit
import SwiftUI

struct WindowCloseGuardView: NSViewRepresentable {
    let willClose: @MainActor () -> Void
    let holdAutoSave: @MainActor () -> (@MainActor () -> Void)
    let planClose: @MainActor () -> DocumentClosePlan?

    func makeCoordinator() -> WindowCloseGuardDelegate {
        WindowCloseGuardDelegate(willClose: willClose, holdAutoSave: holdAutoSave, planClose: planClose)
    }

    func makeNSView(context: Context) -> WindowCloseGuardNSView {
        let view = WindowCloseGuardNSView()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: WindowCloseGuardNSView, context: Context) {
        context.coordinator.willClose = willClose
        context.coordinator.holdAutoSave = holdAutoSave
        context.coordinator.planClose = planClose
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
    var holdAutoSave: @MainActor () -> (@MainActor () -> Void)
    var planClose: @MainActor () -> DocumentClosePlan?

    init(
        willClose: @escaping @MainActor () -> Void = {},
        holdAutoSave: @escaping @MainActor () -> (@MainActor () -> Void) = { {} },
        planClose: @escaping @MainActor () -> DocumentClosePlan?
    ) {
        self.willClose = willClose
        self.holdAutoSave = holdAutoSave
        self.planClose = planClose
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        let resumeAutoSave = holdAutoSave()
        defer { resumeAutoSave() }
        return planClose()?.applyDiscards() == true
    }

    static func confirmApplicationClose(_ windows: [NSWindow]) -> Bool {
        // An application-modal alert can service timers from every window.
        // Hold autosaves even in windows whose prompts have not begun.
        let resumeAutoSaves = windows.compactMap { window in
            (window.delegate as? WindowCloseGuardDelegate)?.holdAutoSave()
        }
        defer { resumeAutoSaves.forEach { $0() } }

        var plans: [DocumentClosePlan] = []
        for window in windows {
            if let guardDelegate = window.delegate as? WindowCloseGuardDelegate {
                guard let plan = guardDelegate.planClose() else { return false }
                plans.append(plan)
            } else if window.delegate?.windowShouldClose?(window) == false {
                return false
            }
        }

        for plan in plans {
            guard plan.applyDiscards() else { return false }
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        willClose()
    }
}

extension View {
    func windowCloseGuard(
        willClose: @escaping @MainActor () -> Void,
        holdAutoSave: @escaping @MainActor () -> (@MainActor () -> Void),
        planClose: @escaping @MainActor () -> DocumentClosePlan?
    ) -> some View {
        background(
            WindowCloseGuardView(willClose: willClose, holdAutoSave: holdAutoSave, planClose: planClose)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

import AppKit
import SwiftUI

struct WindowCloseGuardView: NSViewRepresentable {
    let willDecide: @MainActor () -> Void
    let willClose: @MainActor () -> Void
    let autoSave: AutoSaveScheduler
    let planClose: @MainActor () -> DocumentClosePlan?

    func makeCoordinator() -> WindowCloseGuardDelegate {
        WindowCloseGuardDelegate(
            willDecide: willDecide, willClose: willClose, autoSave: autoSave, planClose: planClose
        )
    }

    func makeNSView(context: Context) -> WindowCloseGuardNSView {
        let view = WindowCloseGuardNSView()
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ nsView: WindowCloseGuardNSView, context: Context) {
        context.coordinator.willDecide = willDecide
        context.coordinator.willClose = willClose
        context.coordinator.autoSave = autoSave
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
        guard let window, let delegate, window.delegate !== delegate else { return }
        delegate.systemDelegate = window.delegate
        window.delegate = delegate
    }
}

@MainActor
final class WindowCloseGuardDelegate: NSObject, NSWindowDelegate {
    /// Runs before this window closes, but not before the app quits.
    var willDecide: @MainActor () -> Void
    var willClose: @MainActor () -> Void
    var autoSave: AutoSaveScheduler
    var planClose: @MainActor () -> DocumentClosePlan?
    /// SwiftUI's own delegate. It saves and restores the window's identity
    /// among other things, so it keeps receiving what this one does not handle.
    nonisolated(unsafe) weak var systemDelegate: (any NSWindowDelegate)?

    init(
        willDecide: @escaping @MainActor () -> Void = {},
        willClose: @escaping @MainActor () -> Void = {},
        autoSave: AutoSaveScheduler = AutoSaveScheduler(),
        planClose: @escaping @MainActor () -> DocumentClosePlan?
    ) {
        self.willDecide = willDecide
        self.willClose = willClose
        self.autoSave = autoSave
        self.planClose = planClose
    }

    override nonisolated func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || systemDelegate?.responds(to: selector) == true
    }

    override nonisolated func forwardingTarget(for selector: Selector!) -> Any? {
        systemDelegate?.responds(to: selector) == true ? systemDelegate : super.forwardingTarget(for: selector)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard systemDelegate?.windowShouldClose?(sender) != false else { return false }
        guard let preparation = autoSave.prepareClose(.window) else { return false }
        if !preparation.hasWrites {
            return confirmClose(preparation)
        }

        preparation.afterWrites { [weak self, weak sender] in
            guard let self, let sender, sender.delegate === self else {
                preparation.release()
                return
            }
            if confirmClose(preparation) { sender.close() }
        }
        return false
    }

    private func confirmClose(_ preparation: DocumentClosePreparation) -> Bool {
        guard preparation.beginDecision() else {
            preparation.release()
            return false
        }
        willDecide()
        let allowed = planClose()?.applyDiscards() == true
        preparation.release(abandoningDocumentActions: allowed)
        return allowed
    }

    static func requestApplicationClose(
        _ windows: [NSWindow],
        replyLater: @escaping @MainActor (Bool) -> Void
    ) -> NSApplication.TerminateReply {
        // Hold every window before waiting or opening the first prompt.
        let schedulers = windows.compactMap { ($0.delegate as? WindowCloseGuardDelegate)?.autoSave }
        guard schedulers.allSatisfy({ $0.canPrepareClose(.application) }) else { return .terminateCancel }
        let preparations = schedulers.compactMap { $0.prepareClose(.application) }
        let waiting = preparations.filter(\.hasWrites)
        if !waiting.isEmpty {
            var remaining = waiting.count
            for preparation in waiting {
                preparation.afterWrites {
                    remaining -= 1
                    if remaining == 0 {
                        replyLater(confirmApplicationClose(windows, preparations: preparations))
                    }
                }
            }
            return .terminateLater
        }
        return confirmApplicationClose(windows, preparations: preparations) ? .terminateNow : .terminateCancel
    }

    private static func confirmApplicationClose(
        _ windows: [NSWindow],
        preparations: [DocumentClosePreparation]
    ) -> Bool {
        var allowed = false
        defer { preparations.forEach { $0.release(abandoningDocumentActions: allowed) } }
        guard preparations.allSatisfy({ $0.beginDecision() }) else { return false }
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
        allowed = true
        return allowed
    }

    func windowWillClose(_ notification: Notification) {
        willClose()
        systemDelegate?.windowWillClose?(notification)
    }
}

extension View {
    func windowCloseGuard(
        willDecide: @escaping @MainActor () -> Void,
        willClose: @escaping @MainActor () -> Void,
        autoSave: AutoSaveScheduler,
        planClose: @escaping @MainActor () -> DocumentClosePlan?
    ) -> some View {
        background(
            WindowCloseGuardView(willDecide: willDecide, willClose: willClose, autoSave: autoSave, planClose: planClose)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

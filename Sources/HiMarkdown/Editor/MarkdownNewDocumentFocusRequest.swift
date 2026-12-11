import AppKit

/// A one-time focus transfer issued when the window creates a document.
@MainActor
final class MarkdownNewDocumentFocusRequest {
    let sessionID: UUID
    private var activeSession: (() -> UUID)?
    var isPending: Bool { activeSession != nil }

    init(sessionID: UUID, activeSession: @escaping () -> UUID) {
        self.sessionID = sessionID
        self.activeSession = activeSession
    }

    func invalidate() {
        activeSession = nil
    }

    func targetsActiveSession() -> Bool {
        guard activeSession?() == sessionID else {
            invalidate()
            return false
        }
        return true
    }
}

extension MarkdownTextViewContainer {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        scheduleNewDocumentFocus()
    }

    func observeNewDocumentFocusAvailability() {
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didEndSheetNotification] {
            NotificationCenter.default.addObserver(
                self, selector: #selector(resumeNewDocumentFocus(_:)), name: name, object: nil
            )
        }
    }

    @objc private func resumeNewDocumentFocus(_ notification: Notification) {
        guard let sourceWindow = notification.object as? NSWindow, sourceWindow === window else { return }
        scheduleNewDocumentFocus()
    }

    func updateNewDocumentFocusRequest(_ request: MarkdownNewDocumentFocusRequest?) {
        let request = request?.sessionID == installedDocumentSessionID ? request : nil
        guard request !== newDocumentFocusRequest else { return }
        newDocumentFocusRequest = request
        scheduleNewDocumentFocus()
    }

    private func scheduleNewDocumentFocus() {
        guard window != nil, let request = newDocumentFocusRequest, request.isPending else { return }
        // Defer until SwiftUI has installed the new binding and finished
        // updating the view. Then recheck the live workspace selection.
        DispatchQueue.main.async { [weak self, weak request] in
            guard let self, let request, request === newDocumentFocusRequest,
                  request.sessionID == installedDocumentSessionID, let window,
                  request.targetsActiveSession(), isCommandTargetWindow, window.attachedSheet == nil else { return }
            if window.makeFirstResponder(textView) { request.invalidate() }
        }
    }
}

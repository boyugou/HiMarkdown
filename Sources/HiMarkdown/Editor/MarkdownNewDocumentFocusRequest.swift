import AppKit

/// A one-time focus transfer issued when the window creates a document.
@MainActor
final class MarkdownNewDocumentFocusRequest {
    let sessionID: UUID
    private var activeSession: (() -> UUID)?
    private weak var originalResponder: NSResponder?
    private var attemptedHandoff = false
    var isPending: Bool { activeSession != nil }

    init(sessionID: UUID, activeSession: @escaping () -> UUID) {
        self.sessionID = sessionID
        self.activeSession = activeSession
    }

    func invalidate() {
        activeSession = nil
    }

    func canTransferFocus(in window: NSWindow) -> Bool {
        // A notification retry must respect a different responder chosen
        // since the original attempt. AppKit may fall back to the window.
        let focused = focusOwner(in: window)
        if attemptedHandoff {
            if let originalResponder, let focused, focused !== window, focused !== originalResponder {
                invalidate()
                return false
            }
        } else {
            attemptedHandoff = true
            originalResponder = focused
        }
        return true
    }

    private func focusOwner(in window: NSWindow) -> NSResponder? {
        let responder = window.firstResponder
        // Multiple controls can reuse the same AppKit field editor.
        if let field = responder as? NSTextView, field.isFieldEditor, let control = field.delegate as? NSControl {
            return control
        }
        return responder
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
        guard let window, let request = newDocumentFocusRequest, request.isPending,
              request.sessionID == installedDocumentSessionID, request.targetsActiveSession(),
              request.canTransferFocus(in: window) else { return }
        // SwiftUI is still reconciling the old auxiliary field during
        // updateNSView. Make the native responder change outside that update.
        DispatchQueue.main.async { [weak self, weak request, weak window] in
            guard let self, let request, let window, self.window === window,
                  newDocumentFocusRequest === request, installedDocumentSessionID == request.sessionID,
                  request.targetsActiveSession(), request.canTransferFocus(in: window),
                  isCommandTargetWindow, window.attachedSheet == nil else { return }
            window.makeFirstResponder(textView)
            if window.firstResponder === textView { request.invalidate() }
        }
    }
}

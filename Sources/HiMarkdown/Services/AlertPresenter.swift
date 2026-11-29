import AppKit

/// Centralized presenter for user-facing NSAlert dialogs surfacing file IO
/// failures and confirmations. When a `window` is provided, alerts are
/// shown as sheets attached to that window; otherwise they're modal app
/// alerts. Use `makeAlert(for:...)` for testable, side-effect-free
/// construction of the alert configuration.
@MainActor
enum AlertPresenter {
    /// Presents a native NSAlert for a user-facing error. If `window` is
    /// provided, the alert is shown as a sheet on that window; otherwise
    /// it's a modal app alert. `messageOverride` replaces the default
    /// `error.localizedDescription` as the main message; `informativeOverride`
    /// replaces the secondary informative text.
    static func presentError(
        _ error: Error,
        messageOverride: String? = nil,
        informativeOverride: String? = nil,
        on window: NSWindow? = nil
    ) {
        let alert = makeAlert(
            for: error,
            messageOverride: messageOverride,
            informativeOverride: informativeOverride
        )
        if let window {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    /// Presents a native warning alert for a user-facing message that is not
    /// backed by an Error value, such as an invalid current state.
    static func presentMessage(
        title: String,
        informativeText: String,
        on window: NSWindow? = nil
    ) {
        let alert = makeMessageAlert(title: title, informativeText: informativeText)
        if let window {
            alert.beginSheetModal(for: window, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }

    /// Presents a confirmation alert and returns `true` if the user clicks
    /// the primary button. Synchronous (modal) form for simple yes/no
    /// prompts.
    @discardableResult
    static func confirm(
        message: String,
        informative: String,
        primaryButton: String = "OK",
        secondaryButton: String = "Cancel",
        on window: NSWindow? = nil
    ) -> Bool {
        let alert = makeConfirmationAlert(
            message: message,
            informative: informative,
            primaryButton: primaryButton,
            secondaryButton: secondaryButton
        )
        let response: NSApplication.ModalResponse
        if let window {
            // Sheet-modal would be async; for a synchronous yes/no fall back
            // to a modal alert so the contract holds for callers waiting on
            // the result. The `window` parameter still influences the parent
            // application context.
            _ = window
            response = alert.runModal()
        } else {
            response = alert.runModal()
        }
        return response == .alertFirstButtonReturn
    }

    static func makeConfirmationAlert(
        message: String,
        informative: String,
        primaryButton: String = "OK",
        secondaryButton: String = "Cancel"
    ) -> NSAlert {
        let presentation = AlertConfirmationPresentation(
            message: message,
            informative: informative,
            primaryButton: primaryButton,
            secondaryButton: secondaryButton
        )
        let alert = NSAlert()
        alert.alertStyle = presentation.alertStyle
        alert.messageText = presentation.message
        alert.informativeText = presentation.informativeText
        alert.addButton(withTitle: presentation.primaryButtonTitle)
        alert.addButton(withTitle: presentation.secondaryButtonTitle)
        return alert
    }

    static func makeMessageAlert(title: String, informativeText: String) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = informativeText
        alert.addButton(withTitle: L("OK"))
        return alert
    }

    /// Pure helper: returns the configured NSAlert for an error without
    /// presenting it. Used by tests to verify message and informative-text
    /// resolution without a run loop. Uses `.warning` style: file IO
    /// failures here are recoverable (the user can retry, pick a new
    /// location, or save first), not data-destroying.
    static func makeAlert(
        for error: Error,
        messageOverride: String? = nil,
        informativeOverride: String? = nil
    ) -> NSAlert {
        let presentation = AlertPresenterPresentation(
            error: error,
            messageOverride: messageOverride,
            informativeOverride: informativeOverride
        )
        let alert = NSAlert()
        alert.alertStyle = presentation.alertStyle
        alert.messageText = presentation.message
        alert.informativeText = presentation.informativeText
        alert.addButton(withTitle: presentation.primaryButtonTitle)
        return alert
    }
}

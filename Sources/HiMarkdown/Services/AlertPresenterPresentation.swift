import AppKit

struct AlertPresenterPresentation: Equatable {
    let message: String
    let informativeText: String
    let primaryButtonTitle: String
    let alertStyle: NSAlert.Style

    init(
        error: Error,
        messageOverride: String?,
        informativeOverride: String?
    ) {
        message = messageOverride ?? error.localizedDescription
        if let informativeOverride {
            informativeText = informativeOverride
        } else if messageOverride != nil {
            informativeText = error.localizedDescription
        } else {
            informativeText = ""
        }
        primaryButtonTitle = "OK"
        alertStyle = .warning
    }
}

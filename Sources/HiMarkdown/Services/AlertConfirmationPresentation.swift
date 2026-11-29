import AppKit

struct AlertConfirmationPresentation: Equatable {
    let message: String
    let informativeText: String
    let primaryButtonTitle: String
    let secondaryButtonTitle: String
    let alertStyle: NSAlert.Style

    init(
        message: String,
        informative: String,
        primaryButton: String,
        secondaryButton: String
    ) {
        self.message = message
        informativeText = informative
        primaryButtonTitle = primaryButton
        secondaryButtonTitle = secondaryButton
        alertStyle = .warning
    }
}

import Foundation

struct AppAlertPresentation: Equatable, Sendable {
    let title: String
    let message: String

    static func documentError(_ message: String) -> AppAlertPresentation {
        AppAlertPresentation(title: L("Document Error"), message: message)
    }

    static func exportError(_ notification: HiMarkdownExportErrorNotification) -> AppAlertPresentation {
        AppAlertPresentation(title: notification.title, message: notification.message)
    }

    static func crashRecoveryError(_ message: String) -> AppAlertPresentation {
        AppAlertPresentation(title: L("Crash Recovery Error"), message: message)
    }
}

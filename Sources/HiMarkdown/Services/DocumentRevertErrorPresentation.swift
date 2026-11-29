import Foundation

struct DocumentRevertErrorPresentation: Equatable {
    let alert: AppAlertPresentation

    init(document: MarkdownDocument, error: Error) {
        alert = .documentError("Could not revert \(document.displayName): \(error.localizedDescription)")
    }
}

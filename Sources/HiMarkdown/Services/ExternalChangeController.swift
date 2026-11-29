import Foundation

struct ExternalChangeCheckResult {
    let warning: ExternalChangeWarning?
    let alert: AppAlertPresentation?
    let preservesExistingWarning: Bool

    init(
        warning: ExternalChangeWarning?,
        alert: AppAlertPresentation?,
        preservesExistingWarning: Bool = false
    ) {
        self.warning = warning
        self.alert = alert
        self.preservesExistingWarning = preservesExistingWarning
    }

    var warningURL: URL? {
        warning?.url
    }
}

struct ExternalChangeController {
    private let hasExternalChanges: (MarkdownDocument) throws -> Bool
    private let externalChangeWarning: (MarkdownDocument) throws -> ExternalChangeWarning?

    init(
        hasExternalChanges: @escaping (MarkdownDocument) throws -> Bool,
        externalChangeWarning: @escaping (MarkdownDocument) throws -> ExternalChangeWarning? = { document in
            guard let url = document.fileURL else { return nil }
            return ExternalChangeWarning(url: url, fingerprint: .missing)
        }
    ) {
        self.hasExternalChanges = hasExternalChanges
        self.externalChangeWarning = externalChangeWarning
    }

    func check(document: MarkdownDocument, lastWarning: ExternalChangeWarning?) throws -> ExternalChangeCheckResult {
        guard document.fileURL != nil else {
            return ExternalChangeCheckResult(warning: nil, alert: nil)
        }

        guard try hasExternalChanges(document) else {
            return ExternalChangeCheckResult(warning: nil, alert: nil)
        }

        guard let warning = try externalChangeWarning(document) else {
            return ExternalChangeCheckResult(warning: nil, alert: nil, preservesExistingWarning: true)
        }

        guard lastWarning != warning else {
            return ExternalChangeCheckResult(warning: nil, alert: nil, preservesExistingWarning: true)
        }

        return ExternalChangeCheckResult(
            warning: warning,
            alert: .documentError(ExternalChangeMessageFormatter.message(for: document, warning: warning))
        )
    }

    func check(document: MarkdownDocument, lastWarningURL: URL?) throws -> ExternalChangeCheckResult {
        let lastWarning = lastWarningURL.map {
            ExternalChangeWarning(url: $0, fingerprint: .missing)
        }
        return try check(document: document, lastWarning: lastWarning)
    }

    func alertForFailedCheck(document: MarkdownDocument, error: Error) -> AppAlertPresentation {
        .documentError("Could not check \(document.displayName) for external changes: \(error.localizedDescription)")
    }
}

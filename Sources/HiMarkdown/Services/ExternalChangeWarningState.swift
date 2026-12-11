import Foundation

struct ExternalChangeWarningState: Equatable {
    private(set) var lastWarning: ExternalChangeWarning?
    private var warningsByDocumentID: [UUID: ExternalChangeWarning] = [:]

    var lastWarningURL: URL? {
        lastWarning?.url
    }

    init(lastWarningURL: URL? = nil) {
        self.lastWarning = lastWarningURL.map {
            ExternalChangeWarning(url: $0, fingerprint: .missing)
        }
    }

    init(lastWarning: ExternalChangeWarning?) {
        self.lastWarning = lastWarning
    }

    mutating func update(for document: MarkdownDocument) {
        if let warning = warningsByDocumentID[document.sessionID],
           warning.url == document.fileURL {
            lastWarning = warning
        } else if document.fileURL != lastWarningURL {
            lastWarning = nil
        }
    }

    mutating func record(_ result: ExternalChangeCheckResult) {
        if let warning = result.warning {
            lastWarning = warning
        } else if !result.preservesExistingWarning {
            lastWarning = nil
        }
    }

    func warning(for document: MarkdownDocument) -> ExternalChangeWarning? {
        if let warning = warningsByDocumentID[document.sessionID],
           warning.url == document.fileURL {
            return warning
        }
        guard document.fileURL == lastWarningURL else {
            return nil
        }
        return lastWarning
    }

    mutating func record(_ result: ExternalChangeCheckResult, for document: MarkdownDocument) {
        if let warning = result.warning {
            warningsByDocumentID[document.sessionID] = warning
            lastWarning = warning
        } else if !result.preservesExistingWarning {
            warningsByDocumentID[document.sessionID] = nil
            if document.fileURL == lastWarningURL {
                lastWarning = nil
            }
        }
    }

    mutating func clear(for document: MarkdownDocument) {
        record(.init(warning: nil, alert: nil), for: document)
    }

    mutating func clear() {
        lastWarning = nil
        warningsByDocumentID.removeAll()
    }
}

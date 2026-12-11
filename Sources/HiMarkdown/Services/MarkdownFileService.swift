import Foundation
import MarkdownCore

struct MarkdownFileService {
    enum FileError: Error, Equatable {
        case externalModificationDetected
        case externalDeletionDetected
    }

    private enum ExternalChangeKind {
        case modified
        case deleted

        var fileError: FileError {
            switch self {
            case .modified:
                return .externalModificationDetected
            case .deleted:
                return .externalDeletionDetected
            }
        }
    }

    private let fileAccess: SecurityScopedFileAccess

    init(fileAccess: SecurityScopedFileAccess = SecurityScopedFileAccess()) {
        self.fileAccess = fileAccess
    }

    func load(_ url: URL) throws -> MarkdownDocument {
        try fileAccess.withReadAccess(to: url) { coordinatedURL in
            let data = try Data(contentsOf: coordinatedURL)
            let decoded = try TextEncoding.decode(data)
            return MarkdownDocument(
                displayName: coordinatedURL.lastPathComponent,
                text: decoded.text,
                fileURL: coordinatedURL,
                savedText: decoded.text,
                loadedFileModificationDate: try modificationDate(for: coordinatedURL),
                lineEnding: LineEnding.detect(in: decoded.text),
                textEncoding: decoded.encoding
            )
        }
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        try write(&document, to: url, rebaseUsing: nil)
    }

    func saveAs(_ document: inout MarkdownDocument, to url: URL, syntaxOptions: MarkdownSyntaxOptions) throws {
        try write(&document, to: url, rebaseUsing: syntaxOptions)
    }

    private func write(_ document: inout MarkdownDocument, to url: URL, rebaseUsing syntaxOptions: MarkdownSyntaxOptions?) throws {
        try fileAccess.withWriteAccess(to: url) { coordinatedURL in
            if let externalChangeKind = try externalChangeKind(for: document, comparedTo: coordinatedURL) {
                throw externalChangeKind.fileError
            }

            let source: String
            if let syntaxOptions, !document.isAutosavedUntitled, let original = document.fileURL {
                source = MarkdownRelativeReferenceRebaser.rebase(
                    document.text, from: original, to: coordinatedURL, syntaxOptions: syntaxOptions
                )
            } else {
                source = document.text
            }
            let textToWrite = document.lineEnding.normalizedTextForSaving(source)
            let data = try document.textEncoding.encodedData(for: textToWrite)
            try data.write(to: coordinatedURL, options: .atomic)
            // Don't leave the app's own quarantine on the user's document: an
            // unnotarized (quarantined) build would otherwise propagate
            // com.apple.quarantine to the saved file, making any later open of it
            // trip Gatekeeper's "unverified" prompt.
            FileQuarantine.remove(from: coordinatedURL)
            // A file provider can delay metadata even after a successful atomic write.
            // The saved-byte snapshot still supports external-change detection.
            let modificationDate = (try? modificationDate(for: coordinatedURL)) ?? .distantPast
            document.fileURL = coordinatedURL
            document.displayName = coordinatedURL.lastPathComponent
            document.text = source
            document.savedText = source
            document.loadedFileModificationDate = modificationDate
            document.comparesExternalChangesByDate = false
            document.lineEnding = LineEnding.detect(in: textToWrite)
            document.isAutosavedUntitled = false
        }
    }

    func hasExternalChanges(for document: MarkdownDocument) throws -> Bool {
        guard let url = document.fileURL else {
            return false
        }

        return try fileAccess.withReadAccess(to: url) { coordinatedURL in
            try hasExternalChanges(for: document, comparedTo: coordinatedURL)
        }
    }

    func externalFileFingerprint(for document: MarkdownDocument) throws -> ExternalFileFingerprint? {
        guard let url = document.fileURL else {
            return nil
        }

        return try fileAccess.withReadAccess(to: url) { coordinatedURL in
            try externalFileFingerprint(for: coordinatedURL)
        }
    }

    private func hasExternalChanges(for document: MarkdownDocument, comparedTo url: URL) throws -> Bool {
        try externalChangeKind(for: document, comparedTo: url) != nil
    }

    private func externalChangeKind(for document: MarkdownDocument, comparedTo url: URL) throws -> ExternalChangeKind? {
        guard document.loadedFileModificationDate != nil else {
            return nil
        }

        guard isSameFileURL(document.fileURL, url) else {
            return nil
        }

        guard FileManager.default.fileExists(atPath: url.path) else {
            return .deleted
        }

        // Post-"Reopen with Encoding": the bytes on disk are legacy-encoded,
        // so re-decoding them for the content comparison below would always
        // read as modified. Compare by modification date until the next save.
        if document.comparesExternalChangesByDate {
            let currentDate = try modificationDate(for: url)
            return currentDate == document.loadedFileModificationDate ? nil : .modified
        }

        let currentData = try Data(contentsOf: url)
        let current = try TextEncoding.decode(currentData)
        let hasModifiedContent = current.encoding != document.textEncoding ||
            lineEndingChanged(from: document.lineEnding, to: LineEnding.detect(in: current.text)) ||
            !textForComparison(current.text).isLiterallyEqual(to: textForComparison(document.savedText))
        return hasModifiedContent ? .modified : nil
    }

    private func lineEndingChanged(from loaded: LineEnding, to current: LineEnding) -> Bool {
        guard loaded != .none,
              current != .none,
              loaded != .mixed,
              current != .mixed else {
            return false
        }

        return loaded != current
    }

    /// Content with all line-ending styles collapsed to `\n`, for comparing disk
    /// bytes against the saved snapshot regardless of newline convention. A save
    /// normalizes the written bytes to the document's single line-ending style,
    /// so the on-disk text can differ from the un-normalized in-memory
    /// `savedText` purely by `\r\n`/`\r` vs `\n`; collapsing both sides keeps that
    /// from reading as an external modification. A genuine line-ending-style
    /// change on disk is detected separately by `lineEndingChanged`.
    private func textForComparison(_ text: String) -> String {
        LineEnding.lf.normalizedTextForSaving(text)
    }

    private func isSameFileURL(_ lhs: URL?, _ rhs: URL) -> Bool {
        lhs?.standardizedFileURL == rhs.standardizedFileURL
    }

    private func modificationDate(for url: URL) throws -> Date {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return attributes[.modificationDate] as? Date ?? .distantPast
    }

    private func externalFileFingerprint(for url: URL) throws -> ExternalFileFingerprint {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .missing
        }

        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return ExternalFileFingerprint(
            exists: true,
            modificationDate: attributes[.modificationDate] as? Date,
            fileSize: (attributes[.size] as? NSNumber)?.uint64Value
        )
    }
}

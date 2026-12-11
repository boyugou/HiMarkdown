import Foundation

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
            try loadContents(at: coordinatedURL, modifiedAt: modificationDate(for: coordinatedURL))
        }
    }

    private func loadContents(at url: URL, modifiedAt: Date?) throws -> MarkdownDocument {
        let decoded = try TextEncoding.decode(Data(contentsOf: url))
        return MarkdownDocument(
            displayName: url.lastPathComponent,
            text: decoded.text,
            fileURL: url,
            savedText: decoded.text,
            loadedFileModificationDate: modifiedAt,
            lineEnding: LineEnding.detect(in: decoded.text),
            textEncoding: decoded.encoding
        )
    }

    /// Read the reload candidate and its warning together. The save path and
    /// this probe use the same comparison against the document's saved bytes.
    func externalDiskChange(for document: MarkdownDocument) throws -> (ExternalFileFingerprint, MarkdownDocument?)? {
        guard let url = document.fileURL, document.loadedFileModificationDate != nil else { return nil }
        return try fileAccess.withReadAccess(to: url) { coordinatedURL in
            let fingerprint = try externalFileFingerprint(for: coordinatedURL)
            guard fingerprint.exists else { return (.missing, nil) }
            if document.comparesExternalChangesByDate {
                // An explicitly reopened legacy encoding cannot be inferred
                // again safely. Keep the current text and offer a reload.
                return fingerprint.modificationDate == document.loadedFileModificationDate
                    ? nil : (fingerprint, nil)
            }
            let loaded = try loadContents(at: coordinatedURL, modifiedAt: fingerprint.modificationDate ?? .distantPast)
            guard differsFromSaved(document, text: loaded.text, encoding: loaded.textEncoding) else { return nil }
            return (fingerprint, loaded)
        }
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        let replacesOriginal = isSameFileURL(document.fileURL, url)
        try fileAccess.withWriteAccess(to: url) { coordinatedURL in
            if replacesOriginal, !isSameFileURL(url, coordinatedURL) {
                throw FileError.externalDeletionDetected
            }
            if let externalChangeKind = try externalChangeKind(for: document, comparedTo: coordinatedURL) {
                throw externalChangeKind.fileError
            }

            let textToWrite = document.lineEnding.normalizedTextForSaving(document.text)
            let data = try document.textEncoding.encodedData(for: textToWrite)
            try data.write(to: coordinatedURL, options: .atomic)
            // Don't leave the app's own quarantine on the user's document: an
            // unnotarized (quarantined) build would otherwise propagate
            // com.apple.quarantine to the saved file, making any later open of it
            // trip Gatekeeper's "unverified" prompt.
            FileQuarantine.remove(from: coordinatedURL)
            document.fileURL = coordinatedURL
            document.displayName = coordinatedURL.lastPathComponent
            document.savedText = document.text
            document.loadedFileModificationDate = try modificationDate(for: coordinatedURL)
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
        return differsFromSaved(document, text: current.text, encoding: current.encoding) ? .modified : nil
    }

    private func differsFromSaved(_ document: MarkdownDocument, text: String, encoding: TextEncoding) -> Bool {
        encoding != document.textEncoding ||
            lineEndingChanged(from: document.lineEnding, to: LineEnding.detect(in: text)) ||
            !textForComparison(text).isLiterallyEqual(to: textForComparison(document.savedText))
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
        lhs?.standardizedFileURL == rhs.standardizedFileURL ||
            lhs?.canonicalDocumentPath == rhs.canonicalDocumentPath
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

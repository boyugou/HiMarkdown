import Foundation
import MarkdownCore

enum ExternalDiskObservation {
    case unchanged(DocumentDiskIdentity?)
    case changed(ExternalFileFingerprint, MarkdownDocument?)
}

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
            let attributes = try FileManager.default.attributesOfItem(atPath: coordinatedURL.path)
            return try loadContents(at: coordinatedURL, attributes: attributes)
        }
    }

    private func loadContents(at url: URL, attributes: [FileAttributeKey: Any]) throws -> MarkdownDocument {
        let decoded = try TextEncoding.decode(Data(contentsOf: url))
        var document = MarkdownDocument(
            displayName: url.lastPathComponent,
            text: decoded.text,
            fileURL: url,
            savedText: decoded.text,
            loadedFileModificationDate: attributes[.modificationDate] as? Date ?? .distantPast,
            lineEnding: LineEnding.detect(in: decoded.text),
            textEncoding: decoded.encoding
        )
        document.diskIdentity = DocumentDiskIdentity(attributes: attributes)
        return document
    }

    /// Read the reload candidate and its warning together. The save path and
    /// this probe use the same comparison against the document's saved bytes.
    func observeExternalDisk(
        for document: MarkdownDocument, requiring expectedIdentity: DocumentDiskIdentity? = nil
    ) throws -> ExternalDiskObservation {
        guard let url = document.fileURL, document.loadedFileModificationDate != nil || expectedIdentity != nil else {
            return .unchanged(document.diskIdentity)
        }
        return try fileAccess.withReadAccess(to: url) { coordinatedURL in
            guard isSameFileURL(url, coordinatedURL),
                  let attributes = try fileAttributesIfPresent(for: coordinatedURL)
            else { return .changed(.missing, nil) }
            let fingerprint = externalFileFingerprint(from: attributes)
            let identity = DocumentDiskIdentity(attributes: attributes)
            if let expectedIdentity, identity != expectedIdentity { return .changed(.missing, nil) }
            guard document.loadedFileModificationDate != nil else { return .unchanged(identity) }
            if document.comparesExternalChangesByDate {
                // An explicitly reopened legacy encoding cannot be inferred
                // again safely. Keep the current text and offer a reload.
                return fingerprint.modificationDate == document.loadedFileModificationDate
                    ? .unchanged(identity)
                    : .changed(fingerprint, nil)
            }
            do {
                let loaded = try loadContents(at: coordinatedURL, attributes: attributes)
                guard differsFromSaved(document, text: loaded.text, encoding: loaded.textEncoding) else {
                    return .unchanged(identity)
                }
                return .changed(fingerprint, loaded)
            } catch TextEncoding.DecodeError.unsupportedEncoding {
                // The saved baseline was readable. These bytes represent an
                // outside change that cannot be reloaded automatically.
                return .changed(fingerprint, nil)
            }
        }
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        try write(&document, to: url, rebaseUsing: nil)
    }

    func saveAs(_ document: inout MarkdownDocument, to url: URL, syntaxOptions: MarkdownSyntaxOptions) throws {
        try write(&document, to: url, rebaseUsing: syntaxOptions)
    }

    private func write(
        _ document: inout MarkdownDocument,
        to url: URL,
        rebaseUsing syntaxOptions: MarkdownSyntaxOptions?
    ) throws {
        let replacesOriginal = isSameFileURL(document.fileURL, url)
        try fileAccess.withWriteAccess(to: url) { coordinatedURL in
            if replacesOriginal || syntaxOptions != nil, !isSameFileURL(url, coordinatedURL) {
                throw FileError.externalDeletionDetected
            }
            // Somebody who chooses the old place of a file that is gone wants it there again.
            if let externalChangeKind = try externalChangeKind(for: document, comparedTo: coordinatedURL),
               externalChangeKind != .deleted || syntaxOptions == nil {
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
            // An atomic write replaces what is at the path. Behind a link it has
            // to replace the file, not the link.
            let file = coordinatedURL.resolvingSymlinksInPath()
            try data.replaceContents(ofFileAt: file)
            document.textEncoding.removeOtherEncodingName(from: file)
            // Don't leave the app's own quarantine on the user's document: an
            // unnotarized (quarantined) build would otherwise propagate
            // com.apple.quarantine to the saved file, making any later open of it
            // trip Gatekeeper's "unverified" prompt.
            FileQuarantine.remove(from: file)
            // A file provider can delay metadata even after a successful atomic write.
            // The saved-byte snapshot still supports external-change detection.
            document.fileURL = coordinatedURL
            document.displayName = coordinatedURL.lastPathComponent
            document.text = source
            document.savedText = source
            let attributes = try? FileManager.default.attributesOfItem(atPath: coordinatedURL.path)
            document.loadedFileModificationDate = attributes?[.modificationDate] as? Date ?? .distantPast
            document.diskIdentity = attributes.flatMap(DocumentDiskIdentity.init(attributes:))
            document.comparesExternalChangesByDate = false
            document.lineEnding = LineEnding.detect(in: textToWrite)
            document.isAutosavedUntitled = false
        }
    }

    /// What a file contains after this app has read or changed it.
    struct Contents: Sendable {
        let text: String
        let encoding: TextEncoding
        let modificationDate: Date?
        let identity: DocumentDiskIdentity?
    }

    /// Changes the text of a file and nothing else about it, and returns what it
    /// contains then. `change` also hears whether the text is readable. Nil, without a change, for a link to a file elsewhere. Bytes
    /// that would not be the same after reading and writing them stay as they are:
    /// nil if there is nothing to change in them, and otherwise an error.
    func rewrite(_ url: URL, _ change: (String, Bool) -> String) throws -> Contents? {
        guard try url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true else { return nil }
        return try fileAccess.withWriteAccess(to: url) { url in
            let bytes = try Data(contentsOf: url)
            guard let (text, encoding) = try? TextEncoding.decode(bytes),
                  try encoding.encodedData(for: text) == bytes else {
                let text = Self.rawText(bytes)
                if change(text, false).isLiterallyEqual(to: text) { return nil }
                throw CocoaError(.fileReadInapplicableStringEncoding)
            }
            let changed = change(text, true)
            if !changed.isLiterallyEqual(to: text) {
                try encoding.encodedData(for: changed).replaceContents(ofFileAt: url)
                FileQuarantine.remove(from: url)
            }
            // A file provider can delay this even after a successful write.
            let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
            return Contents(
                text: changed, encoding: encoding, modificationDate: attributes?[.modificationDate] as? Date,
                identity: attributes.flatMap(DocumentDiskIdentity.init(attributes:))
            )
        }
    }

    /// Makes a copy beside a file, with another text and everything else that the file has.
    func copy(_ url: URL, containing text: String, isTaken: (URL) -> Bool) throws -> URL {
        let copy = WorkspaceFileMutation.uniqueCopyURL(for: url, isTaken: isTaken)
        try FileManager.default.copyItem(at: url.resolvingSymlinksInPath(), to: copy)
        do {
            guard try rewrite(copy, { _, _ in text }) != nil else { throw CocoaError(.fileReadCorruptFile) }
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
        return copy
    }

    /// A character for each byte, to find links in a text of an unknown encoding.
    static func rawText(_ bytes: Data) -> String { String(data: bytes, encoding: .isoLatin1) ?? "" }

    /// This app has read or changed the file just now. If it contains what the
    /// document was saved with, its new date is no change by another app.
    func adoptMetadata(of file: Contents, in document: inout MarkdownDocument) {
        guard !differsFromSaved(document, text: file.text, encoding: file.encoding) else { return }
        document.loadedFileModificationDate = file.modificationDate ?? .distantPast
        document.diskIdentity = file.identity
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

        let fingerprint = try externalFileFingerprint(for: url)
        guard fingerprint.exists else { return .deleted }

        // Post-"Reopen with Encoding": the bytes on disk are legacy-encoded,
        // so re-decoding them for the content comparison below would always
        // read as modified. Compare by modification date until the next save.
        if document.comparesExternalChangesByDate {
            return (fingerprint.modificationDate ?? .distantPast) == document.loadedFileModificationDate
                ? nil
                : .modified
        }

        let currentData = try Data(contentsOf: url)
        do {
            let current = try TextEncoding.decode(currentData)
            return differsFromSaved(document, text: current.text, encoding: current.encoding) ? .modified : nil
        } catch TextEncoding.DecodeError.unsupportedEncoding {
            return .modified
        }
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

    private func externalFileFingerprint(for url: URL) throws -> ExternalFileFingerprint {
        try fileAttributesIfPresent(for: url).map(externalFileFingerprint(from:)) ?? .missing
    }

    private func fileAttributesIfPresent(for url: URL) throws -> [FileAttributeKey: Any]? {
        do {
            return try FileManager.default.attributesOfItem(atPath: url.path)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    private func externalFileFingerprint(from attributes: [FileAttributeKey: Any]) -> ExternalFileFingerprint {
        ExternalFileFingerprint(
            exists: true,
            modificationDate: attributes[.modificationDate] as? Date,
            fileSize: (attributes[.size] as? NSNumber)?.uint64Value
        )
    }
}

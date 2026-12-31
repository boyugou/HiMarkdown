import MarkdownCore
import PlatformKit
import UIKit

enum MarkdownDocumentAppendError: Error, Equatable {
    case documentNotFound
}

@MainActor
enum MarkdownDocumentAppender {
    static func append(_ text: String, toDocumentAt url: URL) async throws {
        if let editor = openEditor(for: url), try await editor.appendToLiveDocument(text) { return }
        try await Task.detached { try appendToFile(text, at: url) }.value
    }

    // A single coordinated read-modify-write keeps simultaneous shortcuts
    // from replacing each other's edits. Preserve the original bytes, including
    // mixed endings and any BOM, and encode just the new suffix.
    private nonisolated static func appendToFile(_ text: String, at url: URL) throws {
        var coordinationError: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forMerging, error: &coordinationError) { file in
            result = Result {
                var bytes = try Data(regularFileAt: file)
                guard let decoded = MarkdownFileEncoding.decode(bytes) else {
                    throw CocoaError(.fileReadInapplicableStringEncoding)
                }
                let addition = suffix(text, after: decoded.text)
                let ending = LineEnding.detect(in: decoded.text)
                let normalized = (ending.stringValue == nil ? LineEnding.lf : ending).normalizedTextForSaving(addition)
                guard let encoded = normalized.data(using: decoded.encoding.encoding) else {
                    throw CocoaError(.fileWriteInapplicableStringEncoding)
                }
                bytes.append(encoded)
                try bytes.replaceContents(ofFileAt: file)
            }
        }
        do {
            if let coordinationError { throw coordinationError }
            guard let result else { throw CocoaError(.fileWriteUnknown) }
            try result.get()
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            throw MarkdownDocumentAppendError.documentNotFound
        }
    }

    private static func openEditor(for url: URL) -> EditorViewController? {
        let workspaces = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .compactMap { $0.rootViewController as? WorkspaceSplitViewController }
        for workspace in workspaces {
            if let editor = workspace.openEditor(for: url) { return editor }
        }
        return nil
    }

    nonisolated static func suffix(_ text: String, after existing: String) -> String {
        guard let last = existing.utf8.last, last != UInt8(ascii: "\n"), last != UInt8(ascii: "\r") else { return text }
        return "\n" + text
    }
}

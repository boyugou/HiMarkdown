import CryptoKit
import Foundation
import MarkdownCore
import os
import PlatformKit

/// Keeps the relative links of documents leading to the same files when the
/// documents have got another place, alone or with their folder.
struct MovedDocumentLinks {
    /// Documents whose files could not be read or written after they had been moved.
    struct Missed: LocalizedError {
        let files: [URL]

        var errorDescription: String? {
            let names = files.prefix(8).map(\.lastPathComponent) + (files.count > 8 ? ["…"] : [])
            return String(
                format: L("Links in these documents may lead to the wrong place now: %@"),
                names.formatted(.list(type: .and, width: .narrow))
            )
        }
    }

    /// By the path of the document below the place that moved.
    typealias Texts = [String: ReplacedText]

    private(set) var missed: [URL] = []
    /// What the documents had before, for the way back.
    private(set) var texts: Texts = [:]
    private let move: Move
    /// The new place without links on the way to it.
    private let place: URL
    private var openFiles: [String: Move.Outcome] = [:]

    /// `returning` has the texts of the move that this one takes back.
    init(from old: URL, to new: URL, returning: Texts = [:], syntaxOptions: MarkdownSyntaxOptions) {
        move = Move(from: old, to: new, returning: returning, syntaxOptions: syntaxOptions)
        place = move.new.deletingLastPathComponent().canonicalDocumentPath
            .appendingPathComponent(move.new.lastPathComponent, isDirectory: false)
    }

    /// Changes every file once, those of open documents and all others below the
    /// new place. `open` has the paths from that place to the documents that windows know.
    mutating func rewriteFiles(open: [String]) {
        var result = Result()
        for path in open.compactMap(pathOfFile) where openFiles[move.key(path)] == nil {
            let (outcome, text) = move.rewriteFile(at: path)
            openFiles[move.key(path)] = outcome
            result.add(outcome, text, at: path, move)
        }
        let others = documents().filter { openFiles[move.key($0)] == nil }
        // A folder can have thousands, and the window waits.
        let results = OSAllocatedUnfairLock(initialState: result)
        DispatchQueue.concurrentPerform(iterations: others.count) { [move] index in
            let path = others[index]
            guard move.concerns(path) else { return }
            let (outcome, text) = move.rewriteFile(at: path)
            results.withLock { $0.add(outcome, text, at: path, move) }
        }
        result = results.withLock { $0 }
        missed = result.failed.sorted().map(move.new.appendingPath(below:))
        texts = result.texts
    }

    private struct Result: Sendable {
        var failed: [String] = []
        var texts: Texts = [:]

        mutating func add(_ outcome: Move.Outcome, _ text: ReplacedText?, at path: String, _ move: Move) {
            if case .failed = outcome { failed.append(path) }
            if let text { texts[move.key(path)] = text }
        }
    }

    /// Changes an open or recently closed document like its file, so that a saved
    /// document stays saved and a change that is not saved yet stays one.
    func follow(_ document: inout MarkdownDocument, at path: String) {
        guard let path = pathOfFile(path) else { return }
        switch openFiles[move.key(path)] {
        case .contains(let file):
            let wasDirty = document.isDirty
            document.savedText = move.text(document.savedText, ofDocumentAt: path)
            document.text = wasDirty ? move.text(document.text, ofDocumentAt: path) : document.savedText
            MarkdownFileService().adoptMetadata(of: file, in: &document)
        case .gone:
            document.text = move.text(document.text, ofDocumentAt: path)
        case .untouched, .failed, nil:
            break
        }
    }

    /// The documents that have moved. A link has moved without the files behind it.
    private func documents() -> [String] {
        let attributes = try? FileManager.default.attributesOfItem(atPath: move.new.path)
        switch attributes?[.type] as? FileAttributeType {
        case .typeRegular:
            return MarkdownFileTypes.isDocument(move.new) ? [""] : []
        case .typeDirectory:
            guard let entries = FileManager.default.enumerator(atPath: move.new.path) else { return [] }
            return entries.compactMap { entry in
                guard let path = entry as? String, MarkdownFileTypes.isDocument(move.new.appendingPath(below: path)),
                      entries.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { return nil }
                return path
            }
        default:
            return []
        }
    }

    /// The path to the file that a window knows by `path`, which can go through a
    /// link. Nil for a file that has not moved.
    private func pathOfFile(_ path: String) -> String? {
        let file = move.new.appendingPath(below: path).canonicalDocumentPath.pathComponents
        let folder = place.pathComponents
        guard file.count >= folder.count, zip(folder, file).allSatisfy(move.isSameName) else { return nil }
        return file.dropFirst(folder.count).joined(separator: "/")
    }
}

/// The text of a document before a move, and how to recognize the one that it had
/// afterwards. Going back brings the old text, because its links cannot always be
/// found again from the new ones: another file can be elsewhere by then.
struct ReplacedText: Equatable, Sendable {
    /// Nil if the move changed nothing in it.
    private let before: String?
    private let after: Data

    init(before: String, after: String) {
        self.before = before.isLiterallyEqual(to: after) ? nil : before
        self.after = Self.digest(after)
    }

    /// Nil if somebody has changed the document since then.
    func returned(from text: String) -> String? {
        guard Self.digest(text) == after else { return nil }
        // An editor can have the same text with other line endings than the file.
        return before.map(LineEnding.detect(in: text).normalizedTextForSaving) ?? text
    }

    private static func digest(_ text: String) -> Data {
        Data(SHA256.hash(data: Data(LineEnding.lf.normalizedTextForSaving(text).utf8)))
    }
}

/// From one place to another, with everything below.
private struct Move: Sendable {
    enum Outcome: Sendable {
        /// What the file contains now.
        case contains(MarkdownFileService.Contents)
        /// A link to a file elsewhere, or bytes without a link that has to change.
        case untouched
        /// Only a window has the text.
        case gone
        case failed
    }

    let old: URL
    let new: URL
    let returning: MovedDocumentLinks.Texts
    let syntaxOptions: MarkdownSyntaxOptions
    let ignoresCase: Bool

    init(
        from old: URL, to new: URL, returning: MovedDocumentLinks.Texts, syntaxOptions: MarkdownSyntaxOptions
    ) {
        self.old = old.standardizedFileURL
        self.new = new.standardizedFileURL
        self.returning = returning
        self.syntaxOptions = syntaxOptions
        let volume = try? new.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey])
        ignoresCase = volume?.volumeSupportsCaseSensitiveNames == false
    }

    func key(_ path: String) -> String {
        let path = path.precomposedStringWithCanonicalMapping
        return ignoresCase ? path.lowercased() : path
    }

    /// Whether the document can have a link that leads out of the place that
    /// moved. Most have none, and need no parsing.
    func concerns(_ path: String) -> Bool {
        if returning[key(path)] != nil { return true }
        let file = new.appendingPath(below: path)
        guard !path.isEmpty, !file.isOnlyInCloud, let bytes = try? Data(contentsOf: file) else { return true }
        return concerns((try? TextEncoding.decode(bytes).text) ?? MarkdownFileService.rawText(bytes), at: path)
    }

    private func concerns(_ text: String, at path: String) -> Bool {
        path.isEmpty || text.contains("..") || text.range(of: "%2e", options: .caseInsensitive) != nil
    }

    func rewriteFile(at path: String) -> (Outcome, ReplacedText?) {
        let file = new.appendingPath(below: path)
        guard !file.isOnlyInCloud else {
            // Reading it would first get it from the network. A new name alone
            // changes nothing in it but a link to itself.
            let isNewName = path.isEmpty && old.deletingLastPathComponent() == new.deletingLastPathComponent()
            return (isNewName ? .untouched : .failed, nil)
        }
        var found: String?
        do {
            let contents = try MarkdownFileService().rewrite(file) { text, isReadable in
                found = text
                return self.text(text, ofDocumentAt: path, isReadable: isReadable)
            }
            return (
                contents.map(Outcome.contains) ?? .untouched,
                found.map { ReplacedText(before: $0, after: contents?.text ?? $0) }
            )
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return (.gone, nil)
        } catch {
            // At its old place, the text that it still has is right again.
            return (.failed, found.map { ReplacedText(before: $0, after: $0) })
        }
    }

    /// In a text that is not readable, the name of a file can look like another one.
    func text(_ text: String, ofDocumentAt path: String, isReadable: Bool = true) -> String {
        if let old = returning[key(path)]?.returned(from: text) { return old }
        guard concerns(text, at: path) else { return text }
        return MarkdownRelativeReferenceRebaser.rebase(
            text, from: old.appendingPath(below: path), to: new.appendingPath(below: path),
            syntaxOptions: syntaxOptions, relocatedTarget: placeOfTarget,
            isMissing: { isReadable && $0.isMissingFile }
        )
    }

    /// Where a file is that was in the place that moved.
    private func placeOfTarget(_ target: URL) -> URL? {
        let place = old.pathComponents, path = target.standardizedFileURL.pathComponents
        guard path.count >= place.count, zip(place, path).allSatisfy(isSameName) else { return nil }
        return path.dropFirst(place.count).reduce(new) { $0.appendingPathComponent($1) }
    }

    func isSameName(_ name: String, _ other: String) -> Bool {
        name.compare(other, options: ignoresCase ? .caseInsensitive : []) == .orderedSame
    }
}

private extension URL {
    /// The system shows the file, and gets its contents when somebody reads it.
    var isOnlyInCloud: Bool {
        var information = stat()
        return lstat(path, &information) == 0 && information.st_flags & UInt32(SF_DATALESS) != 0
    }
}

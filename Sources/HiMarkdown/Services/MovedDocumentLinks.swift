import CryptoKit
import Foundation
import MarkdownCore
import os
import PlatformKit

/// Keeps the links of documents leading to the same files: the relative links of
/// documents that have got another place, alone or with their folder, and the links of
/// other documents to what has moved.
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

    /// Whether a file has moved away from the first place before, while the links to it in the
    /// document at the second one have not followed yet.
    typealias Check = @Sendable (_ target: URL, _ document: URL) -> Bool

    /// By the path of the document below the place that moved.
    typealias Texts = [String: ReplacedText]

    private(set) var missed: [URL] = []
    /// What the documents had before, for the way back.
    private(set) var texts: Texts = [:]
    private let move: Move
    /// The new place without links on the way to it.
    private let place: URL
    private var openFiles: [String: Move.Outcome] = [:]

    /// The documents that are now at the new place of `move`. `step` has all that has moved with it.
    /// `returning` has the texts of the move that this one takes back.
    init(
        _ move: FileMove, in step: [FileMove], returning: Texts = [:], syntaxOptions: MarkdownSyntaxOptions,
        isElsewhere: @escaping Check = { _, _ in false }
    ) {
        var links = Move(from: move.from, to: move.to, returning: returning, syntaxOptions: syntaxOptions)
        links.step = step.map { FileMove(from: $0.from.standardizedFileURL, to: $0.to.standardizedFileURL) }
        links.isElsewhere = isElsewhere
        self.init(links)
    }

    /// The links of these documents in `folder`, which have not moved now. `newText` returns
    /// nil for a text without a link that has to change.
    init(
        in folder: URL, documents: [String], returning: Texts = [:],
        _ newText: @escaping @Sendable (_ text: String, _ path: String) -> String?
    ) {
        var move = Move(from: folder, to: folder, returning: returning, syntaxOptions: .default)
        move.others = (documents, Set(documents.map(move.key)), newText)
        self.init(move)
    }

    private init(_ move: Move) {
        self.move = move
        place = move.new.deletingLastPathComponent().canonicalDocumentPath
            .appendingPathComponent(move.new.lastPathComponent, isDirectory: false)
    }

    /// Where these documents are now.
    var folder: URL { move.new }

    /// Whether a window knows one of these documents by this path.
    func concerns(_ path: String) -> Bool {
        guard let path = pathOfFile(path) else { return false }
        return move.others?.keys.contains(move.key(path)) != false
    }

    /// Files are found again by this, also if a disk that ignores capitals has other ones.
    static func key(_ path: String, ignoresCase: Bool) -> String {
        let path = path.precomposedStringWithCanonicalMapping
        return ignoresCase ? path.lowercased() : path
    }

    /// What to look for links in. Nil if reading the file would first get it from the
    /// network, and for a link to a file elsewhere.
    static func text(of file: URL) -> String? {
        let isLink = try? file.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink
        guard isLink == false, !file.isOnlyInCloud, let bytes = try? Data(regularFileAt: file) else { return nil }
        return (try? TextEncoding.decode(bytes).text) ?? MarkdownFileService.rawText(bytes)
    }

    /// Changes every file once, those of open documents and all others below the
    /// new place. `open` has the paths from that place to the documents that windows know.
    mutating func rewriteFiles(open: [String]) {
        var result = Result()
        for path in open.filter(concerns).compactMap(pathOfFile) where openFiles[move.key(path)] == nil {
            let (outcome, text) = move.rewriteFile(at: path)
            openFiles[move.key(path)] = outcome
            result.add(outcome, text, at: path, move)
        }
        let others = (move.others?.paths ?? documents()).filter { openFiles[move.key($0)] == nil }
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
    var step: [FileMove] = []
    var isElsewhere: MovedDocumentLinks.Check = { _, _ in false }
    /// Nil if the documents themselves have moved.
    var others: (paths: [String], keys: Set<String>, newText: @Sendable (String, String) -> String?)?

    init(
        from old: URL, to new: URL, returning: MovedDocumentLinks.Texts, syntaxOptions: MarkdownSyntaxOptions
    ) {
        self.old = old.standardizedFileURL
        self.new = new.standardizedFileURL
        self.returning = returning
        self.syntaxOptions = syntaxOptions
        ignoresCase = new.isOnVolumeIgnoringCase
    }

    func key(_ path: String) -> String { MovedDocumentLinks.key(path, ignoresCase: ignoresCase) }

    /// Whether the document can have a link that leads out of the place that
    /// moved. Most have none, and need no parsing.
    func concerns(_ path: String) -> Bool {
        if others != nil || path.isEmpty || returning[key(path)] != nil { return true }
        return MovedDocumentLinks.text(of: new.appendingPath(below: path)).map { concerns($0, at: path) } ?? true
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
        if let others { return others.newText(text, path) ?? text }
        guard concerns(text, at: path) else { return text }
        let document = old.appendingPath(below: path)
        return MarkdownRelativeReferenceRebaser.rebase(
            text, from: document, to: new.appendingPath(below: path),
            syntaxOptions: syntaxOptions, relocatedTarget: placeOfTarget,
            isMissing: { isReadable && $0.isMissingFile && !isElsewhere($0, document) }
        )
    }

    /// Where a file is that was in one of the places that have moved.
    private func placeOfTarget(_ target: URL) -> URL? {
        let path = target.standardizedFileURL.pathComponents
        for move in step where path.starts(with: move.from.pathComponents, by: isSameName) {
            return path.dropFirst(move.from.pathComponents.count).reduce(move.to) { $0.appendingPathComponent($1) }
        }
        return nil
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

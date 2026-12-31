import MarkdownCore
import PlatformKit
import UIKit

/// A `UIDocument` over a plain `.md` file. The on-disk bytes are the verbatim
/// Markdown source; this type only bridges them to/from a `String` for the
/// editor, preserving a consistent original line ending (a mixed or absent
/// newline normalizes to LF) and the file's original text encoding and BOM
/// (UTF-8 / UTF-16 / UTF-32), reapplied on write.
///
/// `UIDocument` coordinates reads and writes with sync services and other apps,
/// saves in the background, and reports when another device changed the file.
///
/// It is used from the main thread and from the queue on which `UIDocument` reads and
/// writes. What both touch is behind `sourceLock`; the callbacks are set before it opens.
class MarkdownUIDocument: UIDocument {
    /// The Markdown source, normalized to LF for the editor. The editor owns
    /// undo (through the text view); the host flags the document dirty via
    /// `updateChangeCount` so autosave persists committed edits. Lock-guarded:
    /// it is written on the main actor (per keystroke) and on UIDocument's
    /// background queue (`load`), and read on the background save queue
    /// (`contents`), so the property slot needs synchronization.
    private let sourceLock = NSLock()
    private var _source = ""
    var source: String {
        get { sourceLock.lock(); defer { sourceLock.unlock() }; return _source }
        set { sourceLock.lock(); _source = newValue; sourceLock.unlock() }
    }

    /// Line ending reapplied on write so saving a CRLF document doesn't silently
    /// rewrite every line to LF. A file with a single consistent ending (LF / CRLF
    /// / CR) round-trips; a file with MIXED or no line endings normalizes to LF,
    /// because the editor's LF projection has no single original ending to
    /// reconstruct (macOS, which edits the raw bytes, keeps mixed files verbatim).
    private(set) var lineEnding: LineEnding = .lf

    /// The original file encoding and byte-order mark, reapplied on write so a
    /// UTF-16 / UTF-32 / UTF-8-with-BOM note is not silently downgraded to
    /// UTF-8-without-BOM (changing its bytes) the moment it is edited. UTF-8/16/32
    /// all cover the full Unicode range, so re-encoding the edited text is
    /// lossless; the BOM is prepended explicitly because the decode used an
    /// explicit-endian encoding (which neither strips nor re-adds a BOM).
    private(set) var sourceEncoding: MarkdownFileEncoding = .utf8

    override func contents(forType typeName: String) throws -> Any {
        let text = lineEnding.normalizedTextForSaving(source)
        // UTF-8/16/32 represent all of Unicode, so this never fails for a file we
        // decoded; fall back to UTF-8 rather than throwing away the user's edit.
        guard let body = text.data(using: sourceEncoding.encoding) else {
            return Data(text.utf8)
        }
        return Data(sourceEncoding.bom) + body
    }

    override func open(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        guard !fileURL.isKnownNonregularFile else {
            completionHandler?(false)
            return
        }
        super.open(completionHandler: completionHandler)
    }

    override func load(fromContents contents: Any, ofType typeName: String?) throws {
        guard let data = contents as? Data else { throw CocoaError(.fileReadCorruptFile) }
        guard let decoded = MarkdownFileEncoding.decode(data) else {
            // Fail closed: bytes that are not valid UTF-8 (and carry no recognized
            // BOM) are NOT lossily decoded. `String(decoding:as:)` would replace
            // each invalid byte with U+FFFD, and `contents(forType:)` would then
            // write those replacement characters back — silently corrupting a
            // non-UTF-8 file the moment it is saved. Surfacing a read error leaves
            // the file untouched instead.
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        source = adoptForm(of: decoded)
        knownContents = data
    }

    /// Takes over how a file is written and returns its text with the editor's line endings.
    private func adoptForm(of decoded: (text: String, encoding: MarkdownFileEncoding)) -> String {
        sourceEncoding = decoded.encoding
        let detected = LineEnding.detect(in: decoded.text)
        lineEnding = (detected == .mixed || detected == .none) ? .lf : detected
        return LineEnding.lf.normalizedTextForSaving(decoded.text)
    }

    // MARK: - Changes by others

    /// What someone else wrote into the file since this document last read or wrote it.
    private struct ForeignContents {
        let data: Data
        let date: Date?
    }

    /// The bytes of the file when this document last read or wrote it.
    private var _knownContents: Data?
    private var knownContents: Data? {
        get { sourceLock.withLock { _knownContents } }
        set { sourceLock.withLock { _knownContents = newValue; _foreignContents = nil } }
    }

    /// While this is set nothing is written, because it would replace text that nobody
    /// here has seen. It is found in the background and settled on the main thread.
    private var _foreignContents: ForeignContents?
    private var foreignContents: ForeignContents? { sourceLock.withLock { _foreignContents } }
    var hasForeignContents: Bool { foreignContents != nil }
    /// How often such contents became part of the text.
    private(set) var takenIn = 0

    /// Text that is still being composed, or typed into a table cell, joins `source`.
    var commitPendingInput: (@MainActor @Sendable () -> Void)?
    /// The text now contains what someone else wrote. The editor shows it.
    var onSourceReload: (@MainActor @Sendable (String) -> Void)?
    /// Someone else changed the lines that were changed here, so the person has to decide.
    var onCompetingVersion: (@MainActor @Sendable () -> Void)?

    /// `UIDocument` calls this when the file changed, and would replace unsaved text.
    override func revert(toContentsOf url: URL, completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        lookForChanges(completionHandler)
    }

    /// `UIDocument` compares only the date of the file with the one it noted after its last
    /// save. Another window can write between that save and the note, and its change would
    /// not show here until the next one.
    override func presentedItemDidChange() {
        super.presentedItemDidChange()
        lookForChanges()
    }

    /// Looks into the file. It can change without a message while the app is in the background.
    func lookForChanges(_ completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        performAsynchronousFileAccess {
            guard !self.fileURL.isKnownNonregularFile else {
                self.onMain { _ in completionHandler?(false) }
                return
            }
            var failure: NSError?
            var result = Result<ForeignContents, any Error> { throw CocoaError(.fileReadUnknown) }
            NSFileCoordinator(filePresenter: self).coordinate(
                readingItemAt: self.fileURL, options: .withoutChanges, error: &failure
            ) { url in result = Result { try Self.read(url) } }
            let isMissing: Bool
            let isRead: Bool
            switch result {
            case .success(let found):
                if failure == nil { self.notice(found) }
                isRead = failure == nil
                isMissing = false
            case .failure(let error):
                isRead = false
                isMissing = failure == nil && (error as? CocoaError)?.code == .fileReadNoSuchFile
            }
            self.onMain { document in
                if isMissing, !document.hasUnsavedChanges { document.reportDeletion() }
                completionHandler?(isRead)
            }
        }
    }

    private func onMain(_ work: @escaping @MainActor @Sendable (MarkdownUIDocument) -> Void) {
        // The class says how it is shared; the system's own class does not allow saying so.
        nonisolated(unsafe) let document = self
        DispatchQueue.main.async { work(document) }
    }

    private static func read(_ url: URL) throws -> ForeignContents {
        let data = try Data(regularFileAt: url)
        return ForeignContents(
            data: data, date: try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        )
    }

    /// Runs where files are read and written, one after the other, so what is known does
    /// not change in between.
    @discardableResult
    private func notice(_ found: ForeignContents) -> Bool {
        let isForeign = sourceLock.withLock {
            let isForeign = _knownContents != nil && found.data != _knownContents
            _foreignContents = isForeign ? found : nil
            return isForeign
        }
        if isForeign { onMain { $0.settleForeignContents() } }
        return isForeign
    }

    /// Runs in the background while the file belongs to this document alone.
    override func writeContents(
        _ contents: Any, andAttributes attributes: [AnyHashable: Any]? = nil, safelyTo url: URL,
        for operation: UIDocument.SaveOperation
    ) throws {
        let data = contents as? Data
        if operation == .forOverwriting {
            // A failed comparison gives us no permission to overwrite. Recovery
            // of a missing document uses the separate creation path below.
            let found = try Self.read(url)
            if found.data != data, knownContents == nil || notice(found) {
                throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
            }
        } else if operation == .forCreating, !url.isMissingItem {
            // Another window can put the file back while creation is queued.
            throw CocoaError(.fileWriteFileExists, userInfo: [NSURLErrorKey: url])
        }
        try super.writeContents(contents, andAttributes: attributes, safelyTo: url, for: operation)
        knownContents = data
    }

    /// Brings what someone else wrote into the text. Without unsaved text here it simply
    /// is the text now. Otherwise changes to different lines come together.
    @MainActor
    func settleForeignContents() {
        guard hasForeignContents else { return }
        commitPendingInput?()
        guard let foreign = foreignContents else { return }
        guard let decoded = MarkdownFileEncoding.decode(foreign.data) else {
            onCompetingVersion?()
            return
        }
        let theirs = LineEnding.lf.normalizedTextForSaving(decoded.text)
        let merged: String
        if hasUnsavedChanges {
            let base = knownContents.flatMap(MarkdownFileEncoding.decode)?.text ?? ""
            guard let both = TextMerge.merge(
                base: LineEnding.lf.normalizedTextForSaving(base), ours: source, theirs: theirs
            ) else {
                onCompetingVersion?()
                return
            }
            merged = both
        } else {
            merged = theirs
        }
        _ = adoptForm(of: decoded)
        source = merged
        takenIn += 1
        accept(foreign)
        onSourceReload?(merged)
    }

    /// From now on the file may be written over again.
    private func accept(_ foreign: ForeignContents) {
        sourceLock.withLock {
            _knownContents = foreign.data
            if _foreignContents?.data == foreign.data { _foreignContents = nil }
        }
        fileModificationDate = foreign.date
    }

    /// The file was moved or renamed elsewhere while it is open here.
    var onMove: (@MainActor @Sendable (_ old: URL, _ new: URL) -> Void)?

    /// Gives the open file another place. `UIDocument` pauses editing when someone else
    /// moves the file; as its own presenter it hears about this move only from here.
    func move(to target: URL, completion: @escaping @Sendable ((any Error)?) -> Void) {
        performAsynchronousFileAccess {
            let source = self.fileURL
            var failure: NSError?
            var result = Result<Void, any Error>.success(())
            let coordinator = NSFileCoordinator(filePresenter: self)
            coordinator.coordinate(
                writingItemAt: source, options: .forMoving, writingItemAt: target, options: [], error: &failure
            ) { from, to in
                result = Result {
                    try FileManager.default.moveItem(at: from, to: to)
                    coordinator.item(at: from, didMoveTo: to)
                }
            }
            if let failure { result = .failure(failure) }
            if case .failure(let error) = result { completion(error); return }
            self.presentedItemDidMove(to: target)
            completion(nil)
        }
    }

    /// The file was deleted elsewhere while it is open here. `trash` is its place in
    /// the system's trash, if it went there.
    var onDeletion: (@MainActor @Sendable (_ file: URL, _ trash: URL?) -> Void)?

    private func reportDeletion() {
        let file = fileURL, onDeletion = onDeletion
        Task { @MainActor in onDeletion?(file, nil) }
    }

    override func presentedItemDidMove(to newURL: URL) {
        let old = fileURL, onMove = onMove, onDeletion = onDeletion
        super.presentedItemDidMove(to: newURL)
        Task { @MainActor in
            // Deleting in the Files app is a move into a trash folder.
            if newURL.isInTrash { onDeletion?(old, newURL) } else { onMove?(old, newURL) }
        }
    }

    /// The system says this about a file that is going to be deleted, and also about one
    /// that another app replaces when it saves. The file tells which one it was.
    override func accommodatePresentedItemDeletion(completionHandler: @escaping @Sendable ((any Error)?) -> Void) {
        completionHandler(nil)
        lookForChanges()
    }

    private var isMissing: Bool { fileURL.isMissingItem }

    /// `UIDocument` gives up when something removed the file without telling the app. Text
    /// that is only on screen goes into a new file at the same place.
    override func autosave(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        guard hasUnsavedChanges, isMissing else {
            super.autosave(completionHandler: completionHandler)
            return
        }
        save(to: fileURL, for: .forCreating, completionHandler: completionHandler)
    }

    override func close(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        guard hasUnsavedChanges, isMissing else {
            super.close(completionHandler: completionHandler)
            return
        }
        nonisolated(unsafe) let document = self
        save(to: fileURL, for: .forCreating) { saved in
            if saved { document.closeAfterSaving(completionHandler) }
            else { completionHandler?(false) }
        }
    }

    private func closeAfterSaving(_ completionHandler: (@Sendable (Bool) -> Void)?) {
        super.close(completionHandler: completionHandler)
    }

    /// A document that was deleted while the app was in the background stays deleted.
    /// `UIDocument` would write it again although nothing in it is unsaved.
    override func save(
        to url: URL, for operation: UIDocument.SaveOperation, completionHandler: (@Sendable (Bool) -> Void)? = nil
    ) {
        guard !hasUnsavedChanges, knownContents != nil, isMissing else {
            super.save(to: url, for: operation, completionHandler: completionHandler)
            return
        }
        lookForChanges()
        completionHandler?(true)
    }

    // MARK: - Versions that wait for a decision

    /// What was written elsewhere while this text was changed here: the text that is in
    /// the file now, then the versions that a sync service set aside, newest first. Nil
    /// when one of them cannot be read at the moment, so that none goes away unseen.
    @MainActor
    func otherVersions() async -> [OtherDocumentVersion]? {
        await withCheckedContinuation { done in
            performAsynchronousFileAccess { @Sendable in
                var versions = self.foreignContents
                    .map { [OtherDocumentVersion(contents: $0.data, date: $0.date)] } ?? []
                let setAside = (NSFileVersion.unresolvedConflictVersionsOfItem(at: self.fileURL) ?? [])
                    .sorted { ($0.modificationDate ?? .distantPast) > ($1.modificationDate ?? .distantPast) }
                for version in setAside {
                    guard !version.url.isKnownNonregularFile else { return done.resume(returning: nil) }
                    var contents: Data?
                    // A coordinated read fetches a version that is not on this device yet.
                    NSFileCoordinator(filePresenter: self).coordinate(
                        readingItemAt: version.url, options: .withoutChanges, error: nil
                    ) { contents = try? Data(regularFileAt: $0) }
                    guard let contents else { done.resume(returning: nil); return }
                    versions.append(OtherDocumentVersion(
                        contents: contents, date: version.modificationDate,
                        device: version.localizedNameOfSavingComputer, storage: version.url
                    ))
                }
                done.resume(returning: versions)
            }
        }
    }

    /// The person decided about the text in the file, so the text here may replace it.
    func allowReplacing(_ versions: [OtherDocumentVersion]) {
        for version in versions where version.storage == nil {
            accept(ForeignContents(data: version.contents, date: version.date))
        }
    }

    /// Ends the conflict about `versions`, whose text is gone afterwards. One that
    /// arrived in the meantime stays, and the question comes back for it.
    @MainActor
    func forget(_ versions: [OtherDocumentVersion]) async {
        let settled = Set(versions.compactMap(\.storage))
        guard !settled.isEmpty else { return }
        await withCheckedContinuation { done in
            performAsynchronousFileAccess { @Sendable in
                NSFileCoordinator(filePresenter: self).coordinate(
                    writingItemAt: self.fileURL, options: .contentIndependentMetadataOnly, error: nil
                ) { url in
                    for version in NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []
                        where settled.contains(version.url) {
                        version.isResolved = true
                        try? version.remove()
                    }
                }
                done.resume()
            }
        }
    }
}

struct OtherDocumentVersion: Equatable, Sendable {
    let contents: Data
    var date: Date?
    var device: String?
    /// Where a sync service set it aside. Nil for the text in the document's own file.
    var storage: URL?
}

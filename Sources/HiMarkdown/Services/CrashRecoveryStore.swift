import Foundation

struct RecoveredMarkdownDraft: Equatable {
    let sessionID: UUID
    let displayName: String
    let text: String
    let fileURL: URL?
    let savedText: String
    let lineEnding: LineEnding
    let textEncoding: TextEncoding
    let isAutosavedUntitled: Bool
    let createdAt: Date

    init(
        sessionID: UUID = UUID(),
        displayName: String,
        text: String,
        fileURL: URL?,
        savedText: String,
        lineEnding: LineEnding,
        textEncoding: TextEncoding,
        isAutosavedUntitled: Bool = false,
        createdAt: Date
    ) {
        self.sessionID = sessionID
        self.displayName = displayName
        self.text = text
        self.fileURL = fileURL
        self.savedText = savedText
        self.lineEnding = lineEnding
        self.textEncoding = textEncoding
        self.isAutosavedUntitled = isAutosavedUntitled
        self.createdAt = createdAt
    }

    func restoredDocument() -> MarkdownDocument {
        MarkdownDocument(
            sessionID: sessionID,
            displayName: Self.recoveredDisplayName(from: displayName),
            text: text,
            fileURL: nil,
            savedText: isAutosavedUntitled ? "" : savedText,
            loadedFileModificationDate: nil,
            lineEnding: lineEnding,
            textEncoding: textEncoding
        )
    }

    /// The recovered document's display name carries a single `Recovered `
    /// prefix. A recovered document keeps its session ID, so if it stays dirty
    /// it is re-stored under its already-prefixed name and recovered again;
    /// blindly prepending would stack `Recovered Recovered … Untitled.md` over
    /// successive recoveries. Collapse any existing leading prefixes to exactly
    /// one — this also self-heals drafts already stacked on disk.
    static func recoveredDisplayName(from displayName: String) -> String {
        let prefix = "Recovered "
        var base = displayName
        while base.hasPrefix(prefix) {
            base.removeFirst(prefix.count)
        }
        return prefix + base
    }
}

/// `@unchecked Sendable`: every stored property is an immutable `let`
/// (URL, thread-safe FileManager, @Sendable clock), and all draft IO is
/// totally ordered through `ioQueue` — background writes enqueue async,
/// while clears and loads run `ioQueue.sync`, so a clear issued after a
/// queued write can never be overtaken by it (the write lands first, the
/// clear removes it).
struct CrashRecoveryStore: @unchecked Sendable {
    private let directory: URL
    private let fileManager: FileManager
    private let now: @Sendable () -> Date
    private static let draftPrefix = "RecoveryDraft-"
    private static let draftExtension = "json"
    private static let quarantineMarker = ".invalid-"
    /// One queue for the whole process: stores are value copies of the same
    /// on-disk directory, and ordering must hold across copies.
    private static let ioQueue = DispatchQueue(label: "com.himarkdown.recovery-draft-io", qos: .utility)

    init(
        directory: URL = CrashRecoveryStore.defaultDirectory(),
        fileManager: FileManager = .default,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.directory = directory
        self.fileManager = fileManager
        self.now = now
    }

    /// Synchronous write — the quit/scene-background flush path, where the
    /// draft must be durable before continuing.
    func storeRecoveryDraft(for document: MarkdownDocument) throws {
        try Self.ioQueue.sync {
            try storeRecoveryDraftLocked(for: document)
        }
    }

    /// The debounced per-edit write: encodes and writes on the IO queue so a
    /// multi-megabyte draft no longer stalls the main thread every 500 ms of
    /// typing. Failures hop back to the main actor through `onError`.
    func storeRecoveryDraftInBackground(
        for document: MarkdownDocument,
        onError: @escaping @MainActor @Sendable (Error) -> Void
    ) {
        Self.ioQueue.async {
            do {
                try storeRecoveryDraftLocked(for: document)
            } catch {
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { onError(error) }
                }
            }
        }
    }

    private func storeRecoveryDraftLocked(for document: MarkdownDocument) throws {
        if !document.isDirty && !document.isAutosavedUntitled {
            try clearRecoveryDraftLocked(sessionID: document.sessionID)
            return
        }

        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let payload = RecoveryPayload(document: document, createdAt: now())
        let data = try JSONEncoder().encode(payload)
        try data.write(to: recoveryFileURL(for: document.sessionID), options: .atomic)
    }

    func loadAllRecoveryDrafts() throws -> [RecoveredMarkdownDraft] {
        try Self.ioQueue.sync { try loadAllRecoveryDraftsLocked() }
    }

    private func loadAllRecoveryDraftsLocked() throws -> [RecoveredMarkdownDraft] {
        guard fileManager.fileExists(atPath: directory.path) else {
            return []
        }

        let entries = try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )
        var drafts: [RecoveredMarkdownDraft] = []

        for url in entries.filter(isRecoveryDraftURL).sorted(by: { $0.path < $1.path }) {
            do {
                let data = try Data(contentsOf: url)
                drafts.append(try JSONDecoder().decode(RecoveryPayload.self, from: data).draft)
            } catch {
                // Best-effort: quarantining one unreadable draft must never abort
                // the loop, or a single corrupt file (or a quarantine that itself
                // fails) would block recovery of every other crashed document.
                try? quarantineUnreadableRecoveryDraft(at: url)
            }
        }

        return drafts.sorted { $0.createdAt < $1.createdAt }
    }

    func loadRecoveryDraft() throws -> RecoveredMarkdownDraft? {
        try loadAllRecoveryDrafts().first
    }

    func clearRecoveryDraft(sessionID: UUID) throws {
        try Self.ioQueue.sync {
            try clearRecoveryDraftLocked(sessionID: sessionID)
        }
    }

    private func clearRecoveryDraftLocked(sessionID: UUID) throws {
        let url = recoveryFileURL(for: sessionID)
        guard fileManager.fileExists(atPath: url.path) else {
            return
        }

        try fileManager.removeItem(at: url)
    }

    func clearRecoveryDraft() throws {
        try Self.ioQueue.sync {
            guard fileManager.fileExists(atPath: directory.path) else { return }
            let entries = try fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            )
            for url in entries where isRecoveryDraftURL(url) {
                try fileManager.removeItem(at: url)
            }
        }
    }

    private func recoveryFileURL(for sessionID: UUID) -> URL {
        directory
            .appendingPathComponent("\(Self.draftPrefix)\(sessionID.uuidString)")
            .appendingPathExtension(Self.draftExtension)
    }

    private func isRecoveryDraftURL(_ url: URL) -> Bool {
        guard url.pathExtension == Self.draftExtension else { return false }
        let stem = url.deletingPathExtension().lastPathComponent
        return (stem.hasPrefix(Self.draftPrefix) || stem == "RecoveryDraft")
            && !stem.contains(Self.quarantineMarker)
    }

    private func quarantineUnreadableRecoveryDraft(at url: URL) throws {
        let quarantineURL = nextQuarantineFileURL(for: url)
        try fileManager.moveItem(at: url, to: quarantineURL)
    }

    private func nextQuarantineFileURL(for url: URL) -> URL {
        let timestamp = Int(now().timeIntervalSince1970)
        let baseName = "\(url.deletingPathExtension().lastPathComponent).invalid-\(timestamp)"
        var candidate = directory.appendingPathComponent(baseName).appendingPathExtension("json")
        var suffix = 2

        while fileManager.fileExists(atPath: candidate.path) {
            candidate = directory
                .appendingPathComponent("\(baseName)-\(suffix)")
                .appendingPathExtension("json")
            suffix += 1
        }

        return candidate
    }

    private static func defaultDirectory(fileManager: FileManager = .default) -> URL {
        let applicationSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return applicationSupport
            .appendingPathComponent("Hi Markdown", isDirectory: true)
            .appendingPathComponent("Crash Recovery", isDirectory: true)
    }
}

private struct RecoveryPayload: Codable {
    let sessionID: String?
    let displayName: String
    let text: String
    let filePath: String?
    /// Whether the source differs literally from its saved snapshot at persist time. Storing
    /// this bool instead of the full `savedText` string halves the payload's
    /// near-duplicated text content: no consumer of a restored draft ever
    /// reads the actual saved bytes, only whether the restored document
    /// should reopen dirty (see `draft`, which reconstructs a `savedText`
    /// that reproduces this bool through `MarkdownDocument.isDirty`).
    let isDirty: Bool
    let lineEnding: String
    let textEncoding: String
    let isAutosavedUntitled: Bool?
    let createdAt: Date

    init(document: MarkdownDocument, createdAt: Date) {
        self.sessionID = document.sessionID.uuidString
        self.displayName = document.displayName
        self.text = document.text
        self.filePath = document.fileURL?.path
        self.isDirty = document.isDirty
        self.lineEnding = document.lineEnding.rawValue
        self.textEncoding = document.textEncoding.recoveryRawValue
        self.isAutosavedUntitled = document.isAutosavedUntitled
        self.createdAt = createdAt
    }

    var draft: RecoveredMarkdownDraft {
        RecoveredMarkdownDraft(
            sessionID: sessionID.flatMap(UUID.init(uuidString:)) ?? UUID(),
            displayName: displayName,
            text: text,
            fileURL: filePath.map(URL.init(fileURLWithPath:)),
            savedText: Self.savedText(forText: text, isDirty: isDirty),
            lineEnding: LineEnding(rawValue: lineEnding) ?? .lf,
            textEncoding: TextEncoding(recoveryRawValue: textEncoding),
            isAutosavedUntitled: isAutosavedUntitled ?? false,
            createdAt: createdAt
        )
    }

    /// Reconstructs a `savedText` that reproduces `isDirty` through
    /// `MarkdownDocument.isDirty`'s literal source comparison, without
    /// persisting the real saved bytes. A clean document's `savedText` was
    /// exactly `text`; a dirty one only needs a value guaranteed to differ —
    /// appending a control character `text` cannot itself end with (Markdown
    /// source is never NUL-terminated) guarantees inequality in O(1) extra
    /// space regardless of `text`'s content.
    private static func savedText(forText text: String, isDirty: Bool) -> String {
        isDirty ? text + "\0" : text
    }
}

private extension TextEncoding {
    var recoveryRawValue: String {
        switch self {
        case .utf8:
            "utf8"
        case .utf8BOM:
            "utf8BOM"
        case .utf16LE:
            "utf16LE"
        case .utf16BE:
            "utf16BE"
        }
    }

    init(recoveryRawValue: String) {
        switch recoveryRawValue {
        case "utf8BOM":
            self = .utf8BOM
        case "utf16LE":
            self = .utf16LE
        case "utf16BE":
            self = .utf16BE
        default:
            self = .utf8
        }
    }
}

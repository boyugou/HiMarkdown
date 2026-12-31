import Foundation
import MarkdownExport

struct MarkdownDocument: Equatable, Sendable {
    private(set) var sessionID: UUID
    var displayName: String
    var text: String
    var fileURL: URL?
    var savedText: String
    var loadedFileModificationDate: Date?
    /// Recorded from the same file that supplied the loaded or saved baseline.
    var diskIdentity: DocumentDiskIdentity?
    /// After a manual "Reopen with Encoding", external changes compare by
    /// modification DATE: the on-disk bytes are still in the legacy encoding,
    /// so the normal re-decode-and-compare check would always misread them as
    /// a modification. Reset by the next successful save (which writes UTF-8
    /// and re-arms content comparison).
    var comparesExternalChangesByDate: Bool = false
    var lineEnding: LineEnding
    var textEncoding: TextEncoding
    var isAutosavedUntitled: Bool

    var characterCount: Int {
        text.count
    }

    var isDirty: Bool {
        !text.isLiterallyEqual(to: savedText)
    }

    /// A write can complete while typing continues. Update the disk copy
    /// known to the editor without replacing those later keystrokes.
    @discardableResult
    mutating func advanceSavedBaseline(from saved: Self) -> Bool {
        guard sessionID == saved.sessionID, let destination = saved.fileURL else { return false }
        if fileURL == nil, saved.isAutosavedUntitled {
            fileURL = destination
            displayName = saved.displayName
            isAutosavedUntitled = true
        } else if fileURL != destination, fileURL?.isSameDocument(as: destination) != true {
            return false
        }
        savedText = saved.savedText
        loadedFileModificationDate = saved.loadedFileModificationDate
        diskIdentity = saved.diskIdentity
        comparesExternalChangesByDate = saved.comparesExternalChangesByDate
        lineEnding = saved.lineEnding
        textEncoding = saved.textEncoding
        return true
    }

    /// The user-facing title shown in the window title bar, sidebar tab, and
    /// toolbar status line. For an unsaved document with no file on disk yet,
    /// the first heading in the body is used (like Apple Notes does): a
    /// document opening with `# Project notes` shows as "Project notes"
    /// instead of the placeholder "Untitled". A document that already has a
    /// file on disk keeps its filename.
    var displayedTitle: String {
        if fileURL == nil,
           isUntitledPlaceholder,
           let derived = MarkdownDocumentTitleHeuristic.suggestedTitle(from: text) {
            return derived
        }
        return displayName
    }

    private var isUntitledPlaceholder: Bool {
        let stem = (displayName as NSString).deletingPathExtension
        return displayName.isEmpty || stem.lowercased() == "untitled"
    }

    var needsUserSaveDecision: Bool {
        isDirty || isAutosavedUntitled
    }

    /// Keep an open tab's identity when refreshing its file metadata and text.
    func refreshed(fromDisk loaded: Self) -> Self {
        var refreshed = loaded
        refreshed.sessionID = sessionID
        return refreshed
    }

    /// Replaces the in-memory text after the user explicitly re-decodes the
    /// file with "Reopen with Encoding".
    ///
    /// Legacy encodings chosen from that menu are read-only recovery inputs in
    /// the current product: subsequent saves write Hi Markdown's normal UTF-8
    /// representation. External-change detection switches to date comparison
    /// (`comparesExternalChangesByDate`) so the save path neither misreads the
    /// still-legacy bytes as a conflict nor goes blind to genuine ones.
    mutating func applyManualEncodingReopen(_ decodedText: String, fileModificationDate: Date?) {
        text = decodedText
        savedText = decodedText
        loadedFileModificationDate = fileModificationDate
        comparesExternalChangesByDate = true
        lineEnding = LineEnding.detect(in: decodedText)
        textEncoding = .utf8
        isAutosavedUntitled = false
    }

    var wordCount: Int {
        WordCount.count(in: text)
    }

    var contentCharacterCount: Int {
        statistics.characters
    }

    var contentWordCount: Int {
        statistics.words
    }

    /// Document statistics derived from a single plain-content extraction,
    /// covering words, characters, sentences, paragraphs, lines, and reading
    /// time.
    ///
    /// Memoized by source text (see `MarkdownStatisticsCache`), which collapses
    /// repeated reads of the same text to one computation — but the underlying
    /// `DocumentStatistics.compute` is a full parse, so this synchronous read
    /// belongs to one-shot consumers (the statistics popover, the pre-debounce
    /// fallback). Per-keystroke readers use the debounced value
    /// `EditorWorkspaceView` publishes instead.
    var statistics: DocumentStatistics {
        MarkdownStatisticsCache.shared.statistics(for: text) { text in
            DocumentStatistics.compute(for: text)
        }
    }

    init(
        sessionID: UUID = UUID(),
        displayName: String,
        text: String,
        fileURL: URL?,
        savedText: String,
        loadedFileModificationDate: Date?,
        lineEnding: LineEnding? = nil,
        textEncoding: TextEncoding = .utf8,
        isAutosavedUntitled: Bool = false
    ) {
        self.sessionID = sessionID
        self.displayName = displayName
        self.text = text
        self.fileURL = fileURL
        self.savedText = savedText
        self.loadedFileModificationDate = loadedFileModificationDate
        self.lineEnding = lineEnding ?? LineEnding.detect(in: text)
        self.textEncoding = textEncoding
        self.isAutosavedUntitled = isAutosavedUntitled
    }

    static func == (lhs: MarkdownDocument, rhs: MarkdownDocument) -> Bool {
        lhs.sessionID == rhs.sessionID &&
            lhs.displayName == rhs.displayName &&
            lhs.text.isLiterallyEqual(to: rhs.text) &&
            lhs.fileURL == rhs.fileURL &&
            lhs.savedText.isLiterallyEqual(to: rhs.savedText) &&
            lhs.loadedFileModificationDate == rhs.loadedFileModificationDate &&
            lhs.diskIdentity == rhs.diskIdentity &&
            lhs.lineEnding == rhs.lineEnding &&
            lhs.textEncoding == rhs.textEncoding &&
            lhs.isAutosavedUntitled == rhs.isAutosavedUntitled &&
            lhs.comparesExternalChangesByDate == rhs.comparesExternalChangesByDate
    }

    /// Each new tab needs its own session for selection, autosave and recovery.
    static var empty: MarkdownDocument {
        MarkdownDocument(
            displayName: "Untitled.md",
            text: "",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil,
            lineEnding: LineEnding.none
        )
    }

    static let sample = MarkdownDocument(
        displayName: "Welcome.md",
        text: """
        # Hi Markdown

        Hi Markdown is a native macOS Markdown editor focused on **true WYSIWYG** writing, long-document performance, and plain `.md` files.

        > The editor core is the product.

        ## Built for real writing

        - Inline Markdown rendering without a split preview pane
        - Native Mac selection, undo, paste, find, and keyboard behavior
        - Plain-text persistence that keeps your Markdown portable
        - Long-document rendering designed for sustained daily use

        ```swift
        let product = "Hi Markdown"
        let goal = "native WYSIWYG Markdown"
        ```

        Open a `.md` file, keep writing, and let the source remain yours.
        """,
        fileURL: nil,
        savedText: """
        # Hi Markdown

        Hi Markdown is a native macOS Markdown editor focused on **true WYSIWYG** writing, long-document performance, and plain `.md` files.

        > The editor core is the product.

        ## Built for real writing

        - Inline Markdown rendering without a split preview pane
        - Native Mac selection, undo, paste, find, and keyboard behavior
        - Plain-text persistence that keeps your Markdown portable
        - Long-document rendering designed for sustained daily use

        ```swift
        let product = "Hi Markdown"
        let goal = "native WYSIWYG Markdown"
        ```

        Open a `.md` file, keep writing, and let the source remain yours.
        """,
        loadedFileModificationDate: nil,
        lineEnding: .lf,
        textEncoding: .utf8
    )
}

import Foundation

/// What one document window shows, kept so that the next launch can bring the
/// window back. Holds only documents that have a file: unsaved text is kept by
/// `CrashRecoveryStore`.
struct WindowSession: Codable, Equatable, Sendable {
    struct Tab: Codable, Equatable, Sendable {
        var path: String
        var position: EditorDocumentPosition?

        var url: URL { URL(fileURLWithPath: path) }
    }

    var tabs: [Tab] = []
    var activeTab: Int?
    var folderPath: String?
    var isSidebarVisible = false

    init(
        tabs: [Tab] = [], activeTab: Int? = nil, folderPath: String? = nil, isSidebarVisible: Bool = false
    ) {
        self.tabs = tabs
        self.activeTab = activeTab
        self.folderPath = folderPath
        self.isSidebarVisible = isSidebarVisible
    }

    @MainActor
    init(
        workspace: MarkdownDocumentWorkspace, positions: EditorDocumentPositions,
        folderPath: String?, isSidebarVisible: Bool
    ) {
        self.init(folderPath: folderPath, isSidebarVisible: isSidebarVisible)
        for document in workspace.documents where !document.isAutosavedUntitled {
            guard let url = document.fileURL else { continue }
            if document.sessionID == workspace.activeDocumentID { activeTab = tabs.count }
            tabs.append(Tab(
                path: url.standardizedFileURL.path, position: positions.position(for: document.sessionID)
            ))
        }
    }
}

extension WindowSession {
    /// What this session has in `place`, with the paths below it.
    func paths(below place: URL) -> (tabs: [Int: String], folder: String?) {
        let tabs = tabs.enumerated().reduce(into: [:]) { $0[$1.offset] = $1.element.url.path(below: place) }
        return (tabs, folderPath.flatMap { URL(fileURLWithPath: $0, isDirectory: true).path(below: place) })
    }

    mutating func update(_ paths: (tabs: [Int: String], folder: String?), movedTo place: URL) {
        for (index, path) in paths.tabs { tabs[index].path = place.appendingPath(below: path).path }
        if let folder = paths.folder { folderPath = place.appendingPath(below: folder).path }
    }

    /// Keeps what the next launch has to try again. What is open here again is
    /// like any other tab, and a new folder takes the place of the old one.
    mutating func add(_ unreachable: inout WindowSession) {
        unreachable.tabs.removeAll { tab in tabs.contains { $0.path == tab.path } }
        if folderPath != nil { unreachable.folderPath = nil }
        tabs += unreachable.tabs
        folderPath = folderPath ?? unreachable.folderPath
    }
}

/// Keeps the sessions of the open windows. The system decides whether a window
/// returns at the next launch and gives it the identity it had; its session is
/// then claimed here once.
@MainActor
final class WindowSessionStore {
    static let shared = WindowSessionStore(file: defaultFile())

    private let file: URL
    private let ioQueue = DispatchQueue(label: "com.himarkdown.window-sessions", qos: .utility)
    /// Sessions of the last run whose window has not returned (yet).
    private var waiting: [UUID: WindowSession]
    private var open: [UUID: WindowSession] = [:]
    private var isFinished = false

    init(file: URL) {
        self.file = file
        waiting = (try? Data(contentsOf: file))
            .flatMap { try? JSONDecoder().decode([String: WindowSession].self, from: $0) }
            .map { Dictionary(uniqueKeysWithValues: $0.compactMap { key, value in
                UUID(uuidString: key).map { ($0, value) }
            }) } ?? [:]
    }

    func claim(_ id: UUID) -> WindowSession? {
        guard let session = waiting.removeValue(forKey: id) else { return nil }
        open[id] = session
        return session
    }

    func update(_ session: WindowSession, for id: UUID) {
        guard !isFinished, open[id] != session else { return }
        open[id] = session
        write()
    }

    func remove(_ id: UUID) {
        guard !isFinished, open.removeValue(forKey: id) != nil else { return }
        write()
    }

    /// Writes the windows that are open while the app quits. What happens to
    /// them afterwards is part of quitting and must not change the file.
    func finish(_ sessions: [UUID: WindowSession]) {
        guard !isFinished else { return }
        isFinished = true
        open = sessions
        waiting = [:]
        write()
        waitUntilWritten()
    }

    func waitUntilWritten() {
        ioQueue.sync {}
    }

    private func write() {
        // After a crash the windows of the last run can return one by one.
        let sessions = waiting.merging(open) { _, current in current }
        let content = Dictionary(uniqueKeysWithValues: sessions.map { ($0.key.uuidString, $0.value) })
        ioQueue.async { [file] in
            guard let data = try? JSONEncoder().encode(content) else { return }
            try? FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true
            )
            try? data.write(to: file, options: .atomic)
        }
    }

    private static func defaultFile() -> URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support.appendingPathComponent("Hi Markdown", isDirectory: true)
            .appendingPathComponent("Windows.json", isDirectory: false)
    }
}

import AppKit

/// What a new window starts with. A window without a request returns from the
/// last run or is the first one of a launch.
enum DocumentWindowRequest {
    case empty
    case newDocument
    case files([URL], folder: WorkspaceFolder? = nil)
    case folder(URL)
    /// Moves an open document here from the window that has it.
    case document(UUID, folder: WorkspaceFolder? = nil)
}

/// One open document window as the other windows and the menus see it.
@MainActor
final class DocumentWindow {
    struct Actions {
        let workspace: @MainActor () -> MarkdownDocumentWorkspace
        let session: @MainActor () -> WindowSession
        /// Activates a tab and optionally reveals a passage in it.
        let show: @MainActor (UUID, _ destination: WorkspaceDestination?) -> Void
        /// The document with the text and the place it has at this moment.
        let offer: @MainActor (UUID) -> (document: MarkdownDocument, position: EditorDocumentPosition?)?
        let receive: @MainActor (MarkdownDocument, EditorDocumentPosition?) -> Void
        /// Closes the tab of a document that another window has taken.
        let giveUp: @MainActor (UUID) -> Void
        let autoSave: AutoSaveScheduler
        /// Finds what this window has in a file or folder before that gets another place.
        let follow: @MainActor (URL) -> FileFollower
        /// Finds what this window has of documents whose links change.
        let relink: @MainActor (MovedDocumentLinks) -> FileFollower
        /// Compares the open documents with their files.
        let lookForFileChanges: @MainActor () -> Void
    }

    var id: UUID
    var host: HostingWindowBox?
    let positions = EditorDocumentPositions()
    let folderUndo = SidebarUndo()
    let movedLinks = MovedLinksWork()
    /// The session of the last run while its files are still being read.
    var returningSession: WindowSession?
    /// The tab that session put in front.
    var reopenedDocument: UUID?
    /// What that session had on a disk that is not connected. The next launch tries again.
    var unreachable = WindowSession()
    var actions: Actions?

    init(id: UUID = UUID()) {
        self.id = id
    }

    var window: NSWindow? { host?.window }
    var documents: [MarkdownDocument] { actions?.workspace().documents ?? [] }

    func has(_ session: UUID) -> Bool { documents.contains { $0.sessionID == session } }
}

/// What a window has in a file or folder that gets another place.
struct FileFollower {
    /// The paths from there to the documents that the window knows.
    var documents: [String] = []
    /// Every path by which the window knows a file there, with the new one.
    let moves: @MainActor (_ new: URL) -> [FileMove]
    let follow: @MainActor (_ new: URL, MovedDocumentLinks) -> Void
}

/// Files and folders that get another place in one step.
struct FileRelocation {
    let isTaken: @MainActor (URL) -> Bool
    /// Gets all new places in the order of the old ones, and returns what the way back needs of each.
    let finish: @MainActor (_ new: [URL]) -> [MovedDocumentLinks.Texts]
}

/// The document windows of the app. Keeps one file from being edited in two of
/// them, and opens one when a command needs a window and there is none.
@MainActor
final class DocumentWindows {
    static let shared = DocumentWindows(sessions: .shared, memory: MovedFileMemory())

    /// Opens a window with this identity; set by the scene that declares it.
    var openWindow: (@MainActor (UUID) -> Void)?
    /// A window that lost its place on the screen without saying so counts as closed.
    var windows: [DocumentWindow] { registered.filter { $0.window != nil } }
    private var registered: [DocumentWindow] = []

    private(set) lazy var fileWork = DocumentFileWork(windows: { [weak self] in self?.windows ?? [] })
    private let sessions: WindowSessionStore?
    private let memory: MovedFileMemory?
    /// Returns the place in the Trash.
    let moveToTrash: @MainActor (URL) throws -> URL?
    private let bringForward: @MainActor (NSWindow) -> Void
    private let chooseFile: @MainActor () -> URL?
    private let chooseFolder: @MainActor () -> URL?
    private var requests: [UUID: DocumentWindowRequest] = [:]
    /// The system opens the first window of a launch itself.
    private var hasOpenedWindow = false

    init(
        sessions: WindowSessionStore? = nil,
        memory: MovedFileMemory? = nil,
        moveToTrash: @escaping @MainActor (URL) throws -> URL? = { try WorkspaceFileMutation.moveToTrash($0) },
        bringForward: @escaping @MainActor (NSWindow) -> Void = { window in
            NSApp.activate(ignoringOtherApps: true)
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        },
        chooseFile: @escaping @MainActor () -> URL? = { OpenDocumentPanelPresenter().selectedURL() },
        chooseFolder: @escaping @MainActor () -> URL? = { OpenDocumentPanelPresenter().selectedFolderURL() }
    ) {
        self.sessions = sessions
        self.memory = memory
        self.moveToTrash = moveToTrash
        self.bringForward = bringForward
        self.chooseFile = chooseFile
        self.chooseFolder = chooseFolder
    }

    // MARK: Windows

    func register(_ window: DocumentWindow) {
        hasOpenedWindow = true
        guard !registered.contains(where: { $0 === window }) else { return }
        registered.append(window)
    }

    /// The window is closed for good, so it does not return at the next launch.
    func unregister(_ window: DocumentWindow) {
        registered.removeAll { $0 === window }
        // They hold the window's content, which has the window in turn.
        window.actions = nil
        window.movedLinks.end()
        sessions?.remove(window.id)
        DispatchQueue.main.async { [fileWork] in fileWork.performReadyWork() }
    }

    func open(_ request: DocumentWindowRequest) {
        guard let openWindow else { return }
        let id = UUID()
        requests[id] = request
        openWindow(id)
    }

    func takeRequest(for window: DocumentWindow) -> DocumentWindowRequest? {
        requests.removeValue(forKey: window.id)
    }

    /// A window in the Dock is out of reach for a command, like a closed one.
    private var hasReachableWindow: Bool {
        windows.contains { $0.window?.isMiniaturized == false }
    }

    /// Files and text from other apps wait in their queue. Opens the window
    /// that takes them when no window will come by itself.
    func openWindowForWaitingContent() {
        guard hasOpenedWindow, !hasReachableWindow, requests.isEmpty else { return }
        open(.empty)
    }

    // MARK: Sessions

    func claimSession(for window: DocumentWindow) -> WindowSession? {
        sessions?.claim(window.id)
    }

    func saveSession(of window: DocumentWindow) {
        guard let session = window.actions?.session() else { return }
        sessions?.update(session, for: window.id)
    }

    /// Called once quitting is certain, while the windows are still open.
    func finishSessions() {
        let current = windows.compactMap { window in window.actions.map { (window.id, $0.session()) } }
        sessions?.finish(Dictionary(uniqueKeysWithValues: current))
    }

    // MARK: One file, one tab

    /// Valid only for the synchronous batch that takes the snapshot.
    func openDocumentPaths() -> DocumentPathIndex<UUID> {
        var paths = DocumentPathIndex<UUID>()
        for window in windows {
            for document in window.documents {
                if let url = document.fileURL { paths.register(document.sessionID, at: url) }
            }
        }
        return paths
    }

    /// Find in Folder reads an open tab's draft, including in another window.
    func openTextsForSearch() -> [String: String] {
        var texts: [String: String] = [:]
        for window in windows {
            for document in window.documents {
                if let path = document.fileURL?.standardizedFileURL.path { texts[path] = document.text }
            }
        }
        return texts
    }

    func owner(of url: URL, except session: UUID? = nil) -> (window: DocumentWindow, session: UUID)? {
        for window in windows {
            for document in window.documents where document.sessionID != session {
                if document.fileURL?.isSameDocument(as: url) == true { return (window, document.sessionID) }
            }
        }
        return nil
    }

    func show(_ session: UUID, in window: DocumentWindow, destination: WorkspaceDestination? = nil) {
        window.actions?.show(session, destination)
        bringForward(window)
    }

    func bringForward(_ window: DocumentWindow) {
        if let window = window.window { bringForward(window) }
    }

    /// Whether a document has this name, so that no other file may get it. The
    /// file itself can be gone: the tab then has the only copy of the text.
    /// Documents of `moving`, which is about to get the name, do not count.
    func isTaken(_ url: URL, besides moving: [URL] = []) -> Bool {
        windows.contains { $0.actions?.workspace().hasOpenDocument(at: url, besides: moving) == true }
    }

    /// Brings a document into another window once no write of it is under way.
    func move(_ session: UUID, to target: DocumentWindow) {
        fileWork.perform(moving: session, concerning: { $0.sessionID == session }) { [weak self, weak target] in
            if let self, let target { handOver(session, to: target) }
            return nil
        }
    }

    /// The old window keeps the document until the new one has it. When the new
    /// one was closed while the document was being written, it stays.
    private func handOver(_ session: UUID, to target: DocumentWindow) {
        guard windows.contains(where: { $0 === target }), !target.has(session),
              let source = windows.first(where: { $0.has(session) }),
              let offer = source.actions?.offer(session) else { return }
        target.actions?.receive(offer.document, offer.position)
        if target.has(session) { source.actions?.giveUp(session) }
    }

    // MARK: Files that change

    /// Changes these places, files or folders, while no window writes in them.
    /// `change` calls `finish` with the new places, as long as it has access to them.
    /// `failed` can also get `MovedDocumentLinks.Missed`: the change is made then.
    /// `returning` has the texts of the change that this one takes back, for each place.
    func relocate(
        _ places: [URL],
        returning: [MovedDocumentLinks.Texts] = [],
        isElsewhere: @escaping MovedDocumentLinks.Check = { _, _ in false },
        _ change: @escaping @MainActor (FileRelocation) throws -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        changeFiles(at: places, { [weak self] in
            guard let self else { return }
            // The old names lead nowhere once the change is made.
            let followers = places.map { place in windows.compactMap { $0.actions?.follow(place) } }
            let resolved = places.map(\.canonicalDocumentPath)
            var missed: [URL] = []
            try change(FileRelocation(
                isTaken: { [self] in isTaken($0, besides: places) },
                finish: { [self] new in
                    let step = zip(places, new).map(FileMove.init)
                    return step.indices.map { index in
                        let (move, followers) = (step[index], followers[index])
                        guard move.to.standardizedFileURL != move.from.standardizedFileURL else { return [:] }
                        var links = MovedDocumentLinks(
                            move, in: step, returning: returning.indices.contains(index) ? returning[index] : [:],
                            syntaxOptions: EditorPreferences.currentMarkdownSyntax(), isElsewhere: isElsewhere
                        )
                        links.rewriteFiles(open: followers.flatMap(\.documents))
                        missed += links.missed
                        let moves = [move, FileMove(from: resolved[index], to: move.to)]
                        memory?.follow(moves + followers.flatMap { $0.moves(move.to) })
                        followers.forEach { $0.follow(move.to, links) }
                        forgetMoves(at: move.from)
                        return links.texts
                    }
                }
            ))
            if !missed.isEmpty { throw MovedDocumentLinks.Missed(files: missed) }
        }, failed: failed)
    }

    /// Changes links of documents that stay where they are, while no window writes in them.
    /// `isNeeded` is asked then, and `done` can wait until other windows save again.
    func update(
        _ links: MovedDocumentLinks,
        access: @escaping @MainActor (() -> Void) -> Void,
        isNeeded: @escaping @MainActor () -> Bool,
        done: @escaping @MainActor (MovedDocumentLinks) -> Void
    ) {
        fileWork.perform(concerning: { document in
            document.fileURL?.path(below: links.folder).map(links.concerns) == true
        }, { [weak self] in
            guard let self, isNeeded() else { return nil }
            var links = links
            let followers = windows.compactMap { $0.actions?.relink(links) }
            access { links.rewriteFiles(open: followers.flatMap(\.documents)) }
            followers.forEach { $0.follow(links.folder, links) }
            return { [links] in done(links) }
        })
    }

    /// What has not been saved yet of documents in `folder`, by their paths from there.
    func unsavedTexts(in folder: URL) -> [String: [String]] {
        let ignoresCase = folder.isOnVolumeIgnoringCase
        return windows.flatMap(\.documents).filter(\.isDirty).reduce(into: [:]) { texts, document in
            guard let path = document.fileURL?.canonicalDocumentPath.path(below: folder) else { return }
            texts[MovedDocumentLinks.key(path, ignoresCase: ignoresCase), default: []].append(document.text)
        }
    }

    /// Something else can be at this place from now on, which no sidebar may move back.
    func forgetMoves(at place: URL) {
        windows.forEach { $0.folderUndo.forgetChanges(at: place) }
    }

    /// A file has gone, or is back. Its document can be open in any window.
    func lookForFileChanges() {
        windows.forEach { $0.actions?.lookForFileChanges() }
    }

    func changeFiles(
        at places: [URL], _ change: @escaping @MainActor () throws -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        fileWork.perform(concerning: { document in
            guard let file = document.fileURL else { return false }
            return places.contains { file.path(below: $0) != nil || file.isSameDocument(as: $0) }
        }, {
            do {
                try change()
                return nil
            } catch {
                return { failed(error) }
            }
        })
    }

    // MARK: Commands

    /// Runs the commands that concern windows themselves, and those that open
    /// something while no window is there to do it. Returns false for a command
    /// that a window handles.
    func perform(_ command: Notification.Name, object: Any? = nil, keyWindow: NSWindow? = NSApp?.keyWindow) -> Bool {
        switch command {
        case .newHiMarkdownWindow:
            open(.empty)
            return true
        case .closeHiMarkdownWindow:
            keyWindow?.performClose(nil)
            return true
        case .closeHiMarkdownDocument:
            guard let keyWindow, !hasDocumentToClose(in: keyWindow) else { return false }
            keyWindow.performClose(nil)
            return true
        default:
            guard hasOpenedWindow, !hasReachableWindow else { return false }
            return openWindow(for: command, object: object)
        }
    }

    private func hasDocumentToClose(in window: NSWindow) -> Bool {
        guard let actions = windows.first(where: { $0.window === window })?.actions else { return false }
        return !actions.workspace().isLoneEmptyDefault
    }

    private func openWindow(for command: Notification.Name, object: Any?) -> Bool {
        switch command {
        case .newHiMarkdownDocument:
            open(.newDocument)
        case .openHiMarkdownDocument:
            if let url = chooseFile() { open(.files([url])) }
        case .openHiMarkdownFolder:
            if let url = object as? URL ?? chooseFolder() { open(.folder(url)) }
        case .openHiMarkdownFileURL:
            if let url = object as? URL { open(.files([url])) }
        default:
            return false
        }
        return true
    }

    /// Sends a command from a menu or from a window to where it belongs.
    func post(_ command: Notification.Name, object: Any? = nil) {
        guard !perform(command, object: object) else { return }
        NotificationCenter.default.post(name: command, object: object)
    }
}

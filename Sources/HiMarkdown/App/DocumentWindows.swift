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
        /// Activates a tab and optionally goes to a heading in it.
        let show: @MainActor (UUID, _ heading: String?) -> Void
        /// The document with the text and the place it has at this moment.
        let offer: @MainActor (UUID) -> (document: MarkdownDocument, position: EditorDocumentPosition?)?
        let receive: @MainActor (MarkdownDocument, EditorDocumentPosition?) -> Void
        /// Closes the tab of a document that another window has taken.
        let giveUp: @MainActor (UUID) -> Void
        let autoSave: AutoSaveScheduler
        /// Finds what this window has in a file or folder before that gets another place.
        let follow: @MainActor (URL) -> FileFollower
    }

    var id: UUID
    var host: HostingWindowBox?
    let positions = EditorDocumentPositions()
    let folderUndo = SidebarUndo()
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

struct FileRelocation {
    let isTaken: @MainActor (URL) -> Bool
    /// Returns what the way back needs.
    let finish: @MainActor (_ new: URL) -> MovedDocumentLinks.Texts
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
    private let bringForward: @MainActor (NSWindow) -> Void
    private let chooseFile: @MainActor () -> URL?
    private let chooseFolder: @MainActor () -> URL?
    private var requests: [UUID: DocumentWindowRequest] = [:]
    /// The system opens the first window of a launch itself.
    private var hasOpenedWindow = false

    init(
        sessions: WindowSessionStore? = nil,
        memory: MovedFileMemory? = nil,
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

    func owner(of url: URL, except session: UUID? = nil) -> (window: DocumentWindow, session: UUID)? {
        for window in windows {
            for document in window.documents where document.sessionID != session {
                if document.fileURL?.isSameDocument(as: url) == true { return (window, document.sessionID) }
            }
        }
        return nil
    }

    func show(_ session: UUID, in window: DocumentWindow, heading: String? = nil) {
        window.actions?.show(session, heading)
        bringForward(window)
    }

    func bringForward(_ window: DocumentWindow) {
        if let window = window.window { bringForward(window) }
    }

    /// Whether a document has this name, so that no other file may get it. The
    /// file itself can be gone: the tab then has the only copy of the text.
    /// Documents of `moving`, which is about to get the name, do not count.
    func isTaken(_ url: URL, besides moving: URL? = nil) -> Bool {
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

    /// Changes `place`, a file or a folder, while no window writes in it.
    /// `change` calls `finish` with the new place, as long as it has access to it.
    /// `failed` can also get `MovedDocumentLinks.Missed`: the change is made then.
    /// `returning` has the texts of the change that this one takes back.
    func relocate(
        _ place: URL,
        returning: MovedDocumentLinks.Texts = [:],
        _ change: @escaping @MainActor (FileRelocation) throws -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        changeFiles(at: place, { [weak self] in
            guard let self else { return }
            // The old names lead nowhere once the change is made.
            let followers = windows.compactMap { $0.actions?.follow(place) }
            let resolved = place.canonicalDocumentPath
            var missed: [URL] = []
            try change(FileRelocation(
                isTaken: { [self] in isTaken($0, besides: place) },
                finish: { [self] new in
                    guard new.standardizedFileURL != place.standardizedFileURL else { return [:] }
                    var links = MovedDocumentLinks(
                        from: place, to: new, returning: returning,
                        syntaxOptions: EditorPreferences.currentMarkdownSyntax()
                    )
                    links.rewriteFiles(open: followers.flatMap(\.documents))
                    missed = links.missed
                    let moves = [FileMove(from: place, to: new), FileMove(from: resolved, to: new)]
                    memory?.follow(moves + followers.flatMap { $0.moves(new) })
                    followers.forEach { $0.follow(new, links) }
                    forgetMoves(at: place)
                    return links.texts
                }
            ))
            if !missed.isEmpty { throw MovedDocumentLinks.Missed(files: missed) }
        }, failed: failed)
    }

    /// Something else can be at this place from now on, which no sidebar may move back.
    func forgetMoves(at place: URL) {
        windows.forEach { $0.folderUndo.forgetChanges(at: place) }
    }

    func changeFiles(
        at place: URL, _ change: @escaping @MainActor () throws -> Void,
        failed: @escaping @MainActor (Error) -> Void
    ) {
        fileWork.perform(concerning: { document in
            guard let file = document.fileURL else { return false }
            return file.path(below: place) != nil || file.isSameDocument(as: place)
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

import AppKit
import EditorKit
import SwiftUI
import XCTest
@testable import HiMarkdown

/// The parts of the running app that several windows share. The windows are
/// complete but never on the screen, and no panel opens: what would ask a
/// person is answered or recorded here.
@MainActor
final class HiddenWindowsApp {
    let directory: URL
    let recovery: CrashRecoveryStore
    let disk = HeldDisk()
    let trash: TemporaryTrash
    let sessionFile: URL
    private(set) var windows: DocumentWindows
    private(set) var broughtForward: [NSWindow] = []

    // What a person answers, and what they were asked or told.
    var unsavedChanges: [UnsavedChangesDecision] = []
    private(set) var askedAboutUnsavedChanges: [String] = []
    var chooseEncoding: () -> ManualTextEncoding? = { nil }
    var acceptsReopen = false
    private(set) var askedToDiscard: [String] = []
    var saveLocation: URL?
    var newName: String?
    var newFolder: URL?
    /// The place that the person confirms in the system's save panel.
    var confirmPlace: (URL) -> URL? = { _ in nil }
    /// The answer to the question about links to what has moved.
    var updateLinks: (DocumentPrompts.LinksQuestion) -> DocumentPrompts.LinksAnswer = { _ in .init(updates: false) }
    /// "3 in Notes: Budget.md" for each question.
    private(set) var askedAboutLinks: [String] = []
    private(set) var reports: [String] = []
    var deletesForGood = false
    private(set) var askedAboutDeletion: [String] = []

    private var hosted: [UUID: NSWindow] = [:]
    private var startup = StartupDocumentRestoreCoordinator()
    private let panels: PanelGuard

    init(hostsWorkspacePicker: Bool = false) throws {
        panels = PanelGuard(hostsWorkspacePicker: hostsWorkspacePicker)
        directory = try makeMarkdownTextViewTemporaryDirectory().resolvingSymlinksInPath()
        recovery = CrashRecoveryStore(directory: directory.appendingPathComponent("Recovery"))
        sessionFile = directory.appendingPathComponent("Windows.json")
        trash = TemporaryTrash(in: try makeMarkdownTextViewTemporaryDirectory())
        windows = DocumentWindows()
        relaunch()
    }

    /// Begins a new run of the app with what the last one has left on the disk.
    func relaunch() {
        closeAll()
        startup = StartupDocumentRestoreCoordinator()
        broughtForward = []
        windows = DocumentWindows(
            sessions: WindowSessionStore(file: sessionFile), memory: disk.memory,
            moveToTrash: { [trash] in try WorkspaceFileMutation.moveToTrash($0, fileManager: trash) },
            bringForward: { [weak self] in
                self?.broughtForward.append($0)
                self?.panels.keyWindow = $0
            }
        )
        windows.openWindow = { [weak self] in _ = self?.host($0) }
    }

    func end() {
        disk.end()
        closeAll()
        XCTAssertEqual(panels.opened, [], "a panel would have opened")
        panels.end()
        try? FileManager.default.removeItem(at: directory)
        try? FileManager.default.removeItem(at: trash.directory.deletingLastPathComponent())
    }

    private func closeAll() {
        for window in hosted.values {
            window.delegate = nil
            window.contentView = nil
            window.close()
        }
        hosted = [:]
        panels.keyWindow = nil
    }

    // MARK: Files

    func url(_ path: String) -> URL { directory.appendingPathComponent(path) }

    func file(_ path: String, _ text: String) throws -> URL {
        let url = url(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func text(of url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    func folder(_ url: URL) -> WorkspaceFolder {
        WorkspaceFolder(url: url, nodes: WorkspaceFolderTree.build(at: url, sort: .nameAscending))
    }

    /// Renames a file or a folder as the sidebar does.
    func rename(_ url: URL, to name: String) {
        windows.relocate([url], { relocation in
            _ = relocation.finish([try WorkspaceFileMutation.rename(url, to: name, isTaken: relocation.isTaken)])
        }, failed: { [weak self] in self?.reports.append($0.localizedDescription) })
    }

    /// Moves a file or a folder as dragging in the sidebar does.
    func move(_ url: URL, into folder: URL) {
        let destination = folder.appendingPathComponent(url.lastPathComponent)
        windows.relocate([url], { relocation in
            try WorkspaceFileMutation.move(url, to: destination)
            _ = relocation.finish([destination])
        }, failed: { [weak self] in self?.reports.append($0.localizedDescription) })
    }

    // MARK: Windows

    func open(_ request: DocumentWindowRequest, showing names: [String]) async throws -> DocumentWindow {
        let count = windows.windows.count
        windows.open(request)
        try await wait("a window with \(names)") {
            self.windows.windows.count > count
                && self.windows.windows.last?.documents.map(\.displayName) == names
        }
        return try XCTUnwrap(windows.windows.last)
    }

    /// The system gives a window of the last run its identity back.
    func returnWindow(_ id: UUID) throws -> DocumentWindow {
        let window = host(id)
        return try XCTUnwrap(windows.windows.first { $0.window === window })
    }

    /// Closes the window as its close button does. Returns false when it stays
    /// or closes later.
    @discardableResult
    func close(_ window: DocumentWindow) throws -> Bool {
        let window = try XCTUnwrap(window.window)
        guard window.delegate?.windowShouldClose?(window) != false else { return false }
        window.close()
        removeContentOfClosedWindows()
        return true
    }

    /// A click in this window.
    func use(_ window: DocumentWindow) { panels.keyWindow = window.window }

    /// SwiftUI drops the content of a window that has closed.
    func removeContentOfClosedWindows() {
        let open = Set(windows.windows.compactMap(\.window).map(ObjectIdentifier.init))
        for (id, window) in hosted where !open.contains(ObjectIdentifier(window)) {
            if panels.keyWindow === window { panels.keyWindow = nil }
            window.contentView = nil
            hosted[id] = nil
        }
    }

    /// Runs a menu command in this window.
    func command(_ name: Notification.Name, in window: DocumentWindow, object: Any? = nil) {
        use(window)
        NotificationCenter.default.post(name: name, object: object)
    }

    @discardableResult
    private func host(_ id: UUID) -> NSWindow {
        let disk = disk
        let access = DocumentAccessService(
            loadFile: { try disk.load($0) }, saveFile: { try disk.save(&$0, to: $1) },
            hasExternalChanges: MarkdownFileService().hasExternalChanges,
            externalFileFingerprint: MarkdownFileService().externalFileFingerprint,
            resolveBookmark: disk.resolveBookmark, rememberBookmark: disk.bookmarks.remember,
            rememberRecentDocument: { _ in }, fileAccess: disk.access,
            enclosingFolderAccessURL: disk.enclosingFolder(of:), saveFileAs: { try disk.saveAs(&$0, to: $1) }
        )
        let view = ContentView(
            windowID: .constant(id), documentWindows: windows,
            documentOpenRequests: DocumentOpenRequests(load: disk.open), documentAccessService: access,
            crashRecoveryStore: recovery, startupRestoration: startup, prompts: prompts
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .closable],
            backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        hosted[id] = window
        panels.keyWindow = window
        window.contentView?.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        return window
    }

    private var prompts: DocumentPrompts {
        var prompts = DocumentPrompts()
        prompts.chooseEncoding = { [weak self] in self?.chooseEncoding() }
        prompts.confirmReopen = { [weak self] document, _ in
            self?.askedToDiscard.append(document.text)
            return self?.acceptsReopen == true
        }
        prompts.unsavedChanges = UnsavedChangesPrompt { [weak self] document in
            guard let self else { return .cancel }
            askedAboutUnsavedChanges.append(document.text)
            return unsavedChanges.isEmpty ? .cancel : unsavedChanges.removeFirst()
        }
        prompts.saveLocation = SaveDocumentPanelPresenter { [weak self] _ in self?.saveLocation }
        prompts.newName = { [weak self] _ in self?.newName }
        prompts.newFolder = { [weak self] _ in self?.newFolder }
        prompts.confirmedPlace = { [weak self] in self?.confirmPlace($0) }
        prompts.updatesLinks = { [weak self] question in
            guard let self else { return .init(updates: false) }
            let names = question.names.joined(separator: ", ")
            askedAboutLinks.append("\(question.documents) in \(question.folder): \(names)")
            return updateLinks(question)
        }
        prompts.deletesForGood = { [weak self] in
            self?.askedAboutDeletion.append($0.lastPathComponent)
            return self?.deletesForGood == true
        }
        prompts.report = { [weak self] error, message in
            self?.reports.append("\(message) \(error.localizedDescription)")
        }
        prompts.reportOpenElsewhere = { [weak self] in self?.reports.append("\($0) is open elsewhere") }
        return prompts
    }

    // MARK: Writing

    func editor(in window: DocumentWindow) throws -> MarkdownTextView {
        window.window?.contentView?.layoutSubtreeIfNeeded()
        // On a slow machine, the editor of another tab comes with a later pass. Until then, the one
        // before is there, and can have the same text.
        for _ in 0..<50 where window.positions.editor?.installedDocumentSessionID != window.active?.sessionID
            || window.positions.editor == nil {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            window.window?.contentView?.layoutSubtreeIfNeeded()
        }
        return try XCTUnwrap(window.positions.editor?.textView, "the window has no editor")
    }

    /// What a click on `[[target]]` does.
    func follow(_ target: String, in window: DocumentWindow) throws {
        let links = try XCTUnwrap(editor(in: window).markdownContainer?.folderLinks)
        links.follow(try XCTUnwrap(MarkdownWikilink(target: target)))
    }

    func type(_ text: String, in window: DocumentWindow) throws {
        let editor = try editor(in: window)
        let end = NSRange(location: editor.string.utf16.count, length: 0)
        editor.setSelectedRange(end)
        editor.insertText(text, replacementRange: end)
    }

    /// An input method shows candidates that the person has not confirmed yet.
    func compose(_ text: String, in window: DocumentWindow) throws {
        let editor = try editor(in: window)
        editor.window?.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.setMarkedText(
            text, selectedRange: NSRange(location: text.utf16.count, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
        XCTAssertTrue(editor.hasMarkedText())
    }

    // MARK: Time

    func wait(_ what: String, until condition: () throws -> Bool) async throws {
        let deadline = Date(timeIntervalSinceNow: 20)
        while Date() < deadline {
            layOut()
            if (try? condition()) == true { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out waiting: \(what); windows \(windows.windows.map(\.summary)), told \(reports)")
        throw CancellationError()
    }

    /// The window learns of a save a moment after the file has the text. If the app ended in between,
    /// the next run would offer the same text once more, as after a crash.
    func waitUntilSaved(_ text: String, at url: URL, by window: DocumentWindow) async throws {
        try await wait("\(url.lastPathComponent) is saved") {
            self.text(of: url) == text && window.documents.allSatisfy { !$0.isDirty }
        }
    }

    /// Longer than the delay of an autosave.
    func waitForDebounce() async throws {
        let deadline = Date(timeIntervalSinceNow: 1.3)
        while Date() < deadline {
            layOut()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func layOut() {
        for window in hosted.values { window.contentView?.layoutSubtreeIfNeeded() }
    }
}

extension DocumentWindow {
    var active: MarkdownDocument? { actions?.workspace().activeDocument }
    var texts: [String] { documents.map(\.text) }
    var names: [String] { documents.map(\.displayName) }

    fileprivate var summary: String {
        documents.map { ($0.sessionID == active?.sessionID ? "*" : "") + "\($0.displayName)=\($0.text.prefix(40))" }
            .joined(separator: " | ")
    }
}

/// A disk whose reads and writes a test can hold, with bookmarks that follow a
/// file, and on request the rule of the App Sandbox: only what a bookmark or
/// the person gave can be read and written.
final class HeldDisk: @unchecked Sendable {
    private enum Moment { case before, after }
    private typealias Hold = (moment: Moment, semaphore: DispatchSemaphore)
    private let lock = NSLock()
    private var heldSaves: [String: Hold] = [:]
    private var heldLoads: [String: DispatchSemaphore] = [:]
    private var waiting: [String: DispatchSemaphore] = [:]
    private var begun: [String] = []
    private var finished: [String] = []
    private var given: [String]?
    private var scoped: Set<String> = []
    private var active: [String] = []
    private let suite = "HiddenWindowsApp-\(UUID().uuidString)"
    let bookmarks: SecurityScopedBookmarkStore
    let memory: MovedFileMemory

    init() {
        let defaults = UserDefaults(suiteName: suite)!
        bookmarks = SecurityScopedBookmarkStore(
            userDefaults: defaults, storageKey: "bookmarks", makeBookmarkData: { try $0.bookmarkData() },
            resolveBookmarkData: { data in
                var isStale = false
                let url = try URL(resolvingBookmarkData: data, bookmarkDataIsStale: &isStale)
                return ResolvedSecurityScopedBookmark(url: url, isStale: isStale)
            }
        )
        memory = MovedFileMemory(
            bookmarks: bookmarks, documents: RecentDocumentsStore(userDefaults: defaults),
            folders: RecentFoldersStore(userDefaults: defaults)
        )
    }

    func end() {
        lock.withLock {
            heldSaves = [:]
            heldLoads = [:]
            waiting.values.forEach { $0.signal() }
        }
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
    }

    /// Names of the files whose saves have begun, one for each save.
    var savesBegun: [String] { lock.withLock { begun } }
    /// Names of the files that are being written now.
    var saving: [String] {
        lock.withLock {
            var names = begun
            for name in finished { names.remove(at: names.firstIndex(of: name)!) }
            return names
        }
    }

    /// The next save of this file stops until `letGo`, with the new text on the
    /// disk already or before it is written.
    func holdNextSave(of url: URL, beforeWriting: Bool = false) {
        lock.withLock { heldSaves[url.lastPathComponent] = (beforeWriting ? .before : .after, .init(value: 0)) }
    }

    /// The next read of this path stops until `letGo`.
    func holdNextLoad(of url: URL) {
        lock.withLock { heldLoads[url.lastPathComponent] = .init(value: 0) }
    }

    func isWaiting(for url: URL) -> Bool {
        lock.withLock { waiting[url.lastPathComponent] != nil }
    }

    func letGo(_ url: URL) {
        lock.withLock {
            let name = url.lastPathComponent
            _ = waiting.removeValue(forKey: name)?.signal()
            heldSaves[name]?.semaphore.signal()
            heldLoads[name]?.signal()
        }
    }

    /// From now on only `urls` and what a bookmark gives can be used.
    func sandbox(giving urls: [URL]) {
        lock.withLock {
            given = urls.map(\.path)
            active = []
            scoped = []
        }
    }

    // MARK: What the app calls

    var access: SecurityScopedFileAccess {
        SecurityScopedFileAccess(
            startAccessing: { [self] url in
                lock.withLock {
                    guard scoped.contains(url.path) else { return false }
                    active.append(url.path)
                    return true
                }
            },
            stopAccessing: { [self] url in
                lock.withLock { if let index = active.firstIndex(of: url.path) { active.remove(at: index) } }
            }
        )
    }

    @Sendable
    func resolveBookmark(_ url: URL) throws -> ResolvedSecurityScopedBookmark {
        let resolved = try bookmarks.resolveBookmark(for: url)
        lock.withLock { _ = scoped.insert(resolved.url.path) }
        return resolved
    }

    func enclosingFolder(of file: URL) -> URL? {
        let folder = bookmarks.enclosingFolderAccessURL(for: file)
        if let folder { lock.withLock { _ = scoped.insert(folder.path) } }
        return folder
    }

    /// The same parts as the loader of `DocumentOpenRequests`.
    @Sendable
    func open(_ url: URL, workspace: DocumentOpenRequests.WorkspaceRead?) -> DocumentOpenResult {
        let loader = DocumentFileLoader(
            fileAccess: access,
            bookmarkAccess: SecurityScopedSaveAccess(
                fileAccess: access, resolveBookmark: resolveBookmark, forgetBookmark: { _ in }
            ),
            loadFile: load, rememberBookmark: bookmarks.remember
        )
        return access.withAccess(to: workspace?.folder.map { [$0] } ?? []) {
            DocumentOpenController { try loader.load($0, requiresRequestedPath: workspace != nil) }.open(url)
        }
    }

    func load(_ url: URL) throws -> MarkdownDocument {
        let name = url.lastPathComponent
        let hold = lock.withLock { () -> DispatchSemaphore? in
            let hold = heldLoads.removeValue(forKey: name)
            if let hold { waiting[name] = hold }
            return hold
        }
        if let hold {
            guard !Thread.isMainThread else {
                XCTFail("Waiting for a disk read on the main thread would hang the window")
                throw CocoaError(.fileReadUnknown)
            }
            hold.wait()
        }
        try check(url, .fileReadNoPermission)
        return try MarkdownFileService().load(url)
    }

    func save(_ document: inout MarkdownDocument, to url: URL) throws {
        try write(url) { try MarkdownFileService().save(&document, to: url) }
    }

    func saveAs(_ document: inout MarkdownDocument, to url: URL) throws {
        try write(url) { try MarkdownFileService().saveAs(&document, to: url, syntaxOptions: .default) }
    }

    private func write(_ url: URL, _ save: () throws -> Void) throws {
        let name = url.lastPathComponent
        let hold = lock.withLock { () -> Hold? in
            begun.append(name)
            let hold = heldSaves.removeValue(forKey: name)
            if let hold { waiting[name] = hold.semaphore }
            return hold
        }
        defer { lock.withLock { finished.append(name) } }
        try check(url, .fileWriteNoPermission)
        if hold?.moment == .before { hold?.semaphore.wait() }
        try save()
        if hold?.moment == .after { hold?.semaphore.wait() }
    }

    private func check(_ url: URL, _ error: CocoaError.Code) throws {
        let isAllowed = lock.withLock {
            guard let given else { return true }
            return (given + active).contains { url.path == $0 || url.path.hasPrefix($0 + "/") }
        }
        guard isAllowed else { throw CocoaError(error) }
    }
}

/// Keeps panels and windows off the screen while hidden windows run, and says
/// which of them is in front. Everything is as before afterwards.
@MainActor
private final class PanelGuard {
    private(set) var opened: [String] = []
    /// A window that is not on the screen cannot get the keyboard from the system.
    weak var keyWindow: NSWindow?
    private var restore: [() -> Void] = []

    init(hostsWorkspacePicker: Bool) {
        _ = NSApplication.shared
        let runAlert: @convention(block) (NSAlert) -> Int = { [weak self] alert in
            MainActor.assumeIsolated { self?.opened.append("alert \(alert.messageText)") }
            return NSApplication.ModalResponse.abort.rawValue
        }
        replace(NSAlert.self, #selector(NSAlert.runModal), runAlert)
        let runPanel: @convention(block) (NSSavePanel) -> Int = { [weak self] _ in
            MainActor.assumeIsolated { self?.opened.append("file panel") }
            return NSApplication.ModalResponse.cancel.rawValue
        }
        replace(NSSavePanel.self, #selector(NSSavePanel.runModal), runPanel)
        let sheet: @convention(block) (NSWindow, NSWindow, AnyObject?) -> Void = { [weak self] _, _, _ in
            MainActor.assumeIsolated { self?.opened.append("sheet") }
        }
        if !hostsWorkspacePicker { replace(NSWindow.self, #selector(NSWindow.beginSheet(_:completionHandler:)), sheet) }
        let key: @convention(block) (AnyObject) -> NSWindow? = { [weak self] _ in
            MainActor.assumeIsolated { self?.keyWindow }
        }
        replace(NSApplication.self, #selector(getter: NSApplication.keyWindow), key)
    }

    func end() {
        restore.reversed().forEach { $0() }
        restore = []
    }

    private func replace(_ type: AnyClass, _ selector: Selector, _ block: Any) {
        guard let method = class_getInstanceMethod(type, selector) else { return }
        let original = method_getImplementation(method)
        method_setImplementation(method, imp_implementationWithBlock(block))
        restore.append { method_setImplementation(method, original) }
    }
}

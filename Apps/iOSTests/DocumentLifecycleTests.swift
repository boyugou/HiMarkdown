import XCTest
@testable import HiMarkdowniOS

@MainActor
final class DocumentLifecycleTests: XCTestCase {
    private let locations = OutsideLocations(defaults: UserDefaults(suiteName: "test.\(UUID().uuidString)")!)

    private func reference(_ url: URL) throws -> String {
        try XCTUnwrap(DocumentReference.string(for: url, in: locations))
    }

    private func file(_ source: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(
            UUID().uuidString,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        try locations.add(directory)
        let url = directory.appendingPathComponent("Trip Notes.md")
        try Data(source.utf8).write(to: url)
        return url
    }

    private func startOpening(_ url: URL) -> EditorViewController {
        let host = EditorViewController(document: MarkdownUIDocument(fileURL: url))
        host.loadViewIfNeeded()
        host.view.frame = CGRect(x: 0, y: 0, width: 390, height: 650)
        host.view.layoutIfNeeded()
        host.viewWillAppear(false)
        return host
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(5)
        while !condition() && clock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition())
    }

    func testSlowReadShowsProgressUntilClose() async throws {
        let url = try file("Slow note")
        let document = DelayedReadDocument(fileURL: url)
        let host = EditorViewController(document: document)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previous = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UINavigationController(rootViewController: host)
        window.makeKeyAndVisible()
        defer { window.isHidden = true; previous?.makeKey() }
        host.loadViewIfNeeded()
        let indicator = try XCTUnwrap(host.view.subviews.compactMap { $0 as? UIActivityIndicatorView }.first)
        XCTAssertFalse(indicator.isAnimating)
        try await waitFor { indicator.isAnimating }
        XCTAssertFalse(host.controller.textView.isEditable)
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let shot = XCTAttachment(image: image)
        shot.name = "slow-document-open"
        shot.lifetime = .keepAlways
        add(shot)
        var closed = false
        host.flushAndCloseDocument { closed = $0 }
        XCTAssertFalse(indicator.isAnimating)
        document.finishReading()
        try await waitFor { closed }
        XCTAssertEqual(host.controller.source, "")
    }

    func testCloseDuringOpeningNeverPaintsTheStaleDocument() async throws {
        let source = "原文 é\r\n"
        let url = try file(source)
        let host = startOpening(url)
        XCTAssertFalse(host.controller.textView.isEditable)
        var completions = 0
        for _ in 0..<2 {
            host.flushAndCloseDocument { success in
                XCTAssertTrue(success)
                completions += 1
            }
        }
        XCTAssertEqual(completions, 0)
        try await waitFor { completions == 2 }
        XCTAssertEqual(host.controller.source, "")
        XCTAssertEqual(try Data(contentsOf: url), Data(source.utf8))
    }

    func testAppendWhileOpeningAndRepeatedCloseWriteTheWholeFile() async throws {
        let url = try file("# Café\r\n\r\nOriginal.")
        let host = startOpening(url)
        let appended = try await host.appendToLiveDocument("新\r\n行")
        XCTAssertTrue(appended)
        XCTAssertEqual(host.controller.source, "# Café\n\nOriginal.\n新\n行")
        let expected = Data("# Café\r\n\r\nOriginal.\r\n新\r\n行".utf8)
        XCTAssertEqual(try Data(contentsOf: url), expected)
        var completed = 0
        for _ in 0..<2 {
            host.flushAndCloseDocument { success in
                XCTAssertTrue(success)
                XCTAssertEqual(try? Data(contentsOf: url), expected)
                completed += 1
            }
        }
        XCTAssertEqual(completed, 0)
        try await waitFor { completed == 2 }
    }

    /// Tags of the Files app are attached to a file like this.
    func testSavingKeepsTheCreationDateAndWhatIsAttachedToTheFile() async throws {
        let url = try file("Old"), created = Date(timeIntervalSince1970: 1_000_000_000)
        XCTAssertEqual(setxattr(url.path, "com.example.note", "kept", 4, 0, 0), 0)
        try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: url.path)
        let document = MarkdownUIDocument(fileURL: url)
        let opened = await document.open()
        XCTAssertTrue(opened)
        document.source = "New"
        document.updateChangeCount(.done)
        let closed = await document.close()
        XCTAssertTrue(closed)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "New")
        XCTAssertEqual(getxattr(url.path, "com.example.note", nil, 0, 0, 0), 4)
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.creationDate] as? Date, created)
    }

    func testAutosaveKeepsCommittedTextAndCloseFinishesPendingInput() async throws {
        let url = try file("标题\r\n原文")
        let document = MarkdownUIDocument(fileURL: url)
        let host = EditorViewController(document: document)
        host.loadViewIfNeeded()
        host.viewWillAppear(false)
        let controller = host.controller
        let view = controller.textView
        try await waitFor { controller.source == "标题\n原文" }
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        view.insertText("📝")
        view.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0))
        XCTAssertNotNil(view.markedTextRange)
        let saved = await withCheckedContinuation { continuation in
            document.autosave { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(saved)
        XCTAssertEqual(try Data(contentsOf: url), Data("标题\r\n原文📝".utf8))
        XCTAssertNotNil(view.markedTextRange)
        view.setMarkedText("中文", selectedRange: NSRange(location: 2, length: 0))
        let closed = await withCheckedContinuation { continuation in
            host.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(closed)
        XCTAssertEqual(try Data(contentsOf: url), Data("标题\r\n原文📝中文".utf8))
        let reopened = startOpening(url)
        try await waitFor { reopened.controller.source == "标题\n原文📝中文" }
        let closedAgain = await withCheckedContinuation { continuation in
            reopened.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(closedAgain)
    }

    func testClosingACellInABorderlessTablePreservesTheFileBytes() async throws {
        let source = "姓名| Status | 备注\r\n:---|---:|---\r\n𠀀👩🏽‍💻| old   | cafe\u{301}\\|研究\r\n\r\n正文"
        let url = try file(source)
        let host = startOpening(url)
        let editor = host.controller
        try await waitFor { editor.textView.isEditable && !editor.source.isEmpty }
        let cell = try XCTUnwrap(editor.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 1))
        XCTAssertTrue(editor.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)))
        let field = try XCTUnwrap(editor.activeCellField)
        XCTAssertEqual(field.text, "old")
        field.text = "已完成"
        let closed = await withCheckedContinuation { continuation in
            host.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(closed)
        XCTAssertEqual(try Data(contentsOf: url), Data(source.replacingOccurrences(of: "old", with: "已完成").utf8))
    }

    func testAppendWhileEditingCellPreservesDraftAndSelectionUntilClose() async throws {
        let source = "| Name | Value |\n| --- | --- |\n| Café | 1 |\n"
        let url = try file(source)
        let host = startOpening(url)
        let editor = host.controller
        try await waitFor { editor.source == source }
        let cell = try XCTUnwrap(editor.tableCellContext(carrierLocation: 0, displayRow: 1, displayColumn: 0))
        XCTAssertTrue(editor.beginTableCellEdit(at: CGPoint(x: cell.cellRect.midX, y: cell.cellRect.midY)))
        let field = try XCTUnwrap(editor.activeCellField)
        field.text = "未提交"
        field.selectedRange = NSRange(location: 1, length: 1)
        let appended = try await host.appendToLiveDocument("尾注")
        XCTAssertTrue(appended)
        XCTAssertIdentical(editor.activeCellField, field)
        XCTAssertEqual(field.text, "未提交")
        XCTAssertEqual(field.selectedRange, NSRange(location: 1, length: 1))
        let closed = await withCheckedContinuation { continuation in
            host.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(closed)
        XCTAssertEqual(
            try String(contentsOf: url, encoding: .utf8),
            source.replacingOccurrences(of: "Café", with: "未提交") + "尾注"
        )
    }

    func testFailedCloseRestoresLoadedSourceAndAllowsRetry() async throws {
        let url = try file("Keep this draft")
        let document = FailsFirstCloseDocument(fileURL: url)
        let host = EditorViewController(document: document)
        host.loadViewIfNeeded()
        host.viewWillAppear(false)
        let first = await withCheckedContinuation { continuation in
            host.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertFalse(first)
        XCTAssertEqual(host.controller.source, "Keep this draft")
        XCTAssertTrue(host.controller.textView.isEditable)
        let appended = try await host.appendToLiveDocument("A later edit")
        XCTAssertTrue(appended)
        let retry = await withCheckedContinuation { continuation in
            host.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(retry)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Keep this draft\nA later edit")
    }

    func testFailedFinalSaveCancelsFileMutationAndKeepsEditedDocumentSelected() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let url = try file("Saved")
        let other = try file("Other")
        let split = WorkspaceSplitViewController(
            locations: locations,
            makeDocument: FailsFirstCloseDocument.init(fileURL:)
        )
        split.openDocument(url)
        let host = try XCTUnwrap(split.openEditor(for: url))
        host.loadViewIfNeeded()
        host.viewWillAppear(false)
        try await waitFor { host.controller.source == "Saved" }
        host.controller.apply(
            replacementRange: NSRange(location: 5, length: 0),
            replacementString: " draft",
            selectedAfter: NSRange(location: 11, length: 0)
        )
        let item = MyFilesItem(url: url, isDirectory: false, modifiedDate: Date(), size: 5)
        var cancelled = false
        split.changeFiles([item], onCloseFailure: { cancelled = true }) { complete in
            XCTFail("File operation ran despite the failed final save")
            complete([])
        }
        split.openDocument(other)
        try await waitFor { cancelled }
        XCTAssertIdentical(split.openEditor(for: url), host)
        XCTAssertEqual(EditorPreferenceStore.lastOpenedDocument, try reference(url))
        XCTAssertEqual(host.controller.source, "Saved draft")
        XCTAssertTrue(host.controller.textView.isEditable)
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Saved draft")
    }

    func testMovingParentFolderSavesDraftAndFollowsTheNestedDocument() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? manager.removeItem(at: root) }
        let folder = root.appendingPathComponent("Notes", isDirectory: true)
        let nested = folder.appendingPathComponent("Travel", isDirectory: true)
        try manager.createDirectory(at: nested, withIntermediateDirectories: true)
        let url = nested.appendingPathComponent("Diary.md")
        try Data("Day one".utf8).write(to: url)
        let item = MyFilesItem(url: folder, isDirectory: true, modifiedDate: Date(), size: 1)
        XCTAssertNil(item.relativePath(to: root.appendingPathComponent("Notes-old/Diary.md")))
        let split = WorkspaceSplitViewController(locations: locations)
        split.openDocument(url)
        let host = try XCTUnwrap(split.openEditor(for: url))
        let appended = try await host.appendToLiveDocument("京都")
        XCTAssertTrue(appended)

        let renamed = root.appendingPathComponent("Archive", isDirectory: true)
        let expected = renamed.appendingPathComponent("Travel/Diary.md")
        let bytes = Data("Day one\n京都".utf8)
        split.changeFiles([item]) { complete in
            XCTAssertEqual(try? Data(contentsOf: url), bytes)
            do { try manager.moveItem(at: folder, to: renamed) }
            catch { XCTFail(error.localizedDescription) }
            complete([(item, renamed)])
        }
        try await waitFor { split.currentOpenDocumentURL == expected }
        XCTAssertEqual(try Data(contentsOf: expected), bytes)
        XCTAssertFalse(manager.fileExists(atPath: url.path))
        split.closeCurrentDocument()
    }

    func testFileMoveDoesNotReplaceALaterSidebarSelection() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let sourceURL = try file("Initial")
        let nextURL = try file("Selected later")
        let split = WorkspaceSplitViewController(locations: locations)
        split.openDocument(sourceURL)
        let outgoing = try XCTUnwrap(split.openEditor(for: sourceURL))
        outgoing.loadViewIfNeeded()
        outgoing.viewWillAppear(false)
        let item = MyFilesItem(url: sourceURL, isDirectory: false, modifiedDate: Date(), size: 7)
        var changeRan = false
        split.changeFiles([item]) { complete in
            changeRan = true
            complete([(item, sourceURL.appendingPathExtension("renamed"))])
        }
        split.openDocument(nextURL)
        try await waitFor { split.currentOpenDocumentURL == nextURL }
        XCTAssertTrue(changeRan)
        split.closeCurrentDocument()
    }

    func testOpeningAnotherMovingNoteWaitsForItsFinalLocation() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let first = try file("First")
        let second = try file("Second")
        let target = try MyFilesStore().createFolder(named: "Destination", in: first.deletingLastPathComponent())
        let items = [first, second].map { MyFilesItem(url: $0, isDirectory: false, modifiedDate: .now, size: 0) }
        let split = WorkspaceSplitViewController(locations: locations)
        split.openDocument(first)
        let outgoing = try XCTUnwrap(split.openEditor(for: first))
        outgoing.loadViewIfNeeded()
        outgoing.viewWillAppear(false)
        try await waitFor { outgoing.controller.source == "First" }

        var finishMove: (([(item: MyFilesItem, destination: URL?)]) -> Void)?
        split.changeFiles(items) { finishMove = $0 }
        try await waitFor { finishMove != nil }
        split.openDocument(second)
        XCTAssertNil(split.currentOpenDocumentURL, "The editor waits for the final path")

        let moved = try MyFilesStore().move(items, into: target).places
        finishMove?(items.map { ($0, moved[$0.url]) })
        let expected = try XCTUnwrap(moved[second])
        try await waitFor { split.currentOpenDocumentURL == expected }
        XCTAssertEqual(try String(contentsOf: expected, encoding: .utf8), "Second")
        split.closeCurrentDocument()
    }

    func testNavigationCanLeaveAHeldReadBeforeItFinishes() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let slow = try file("Waiting for a download")
        let next = try file("Already here")
        let delayed = DelayedReadDocument(fileURL: slow)
        let split = WorkspaceSplitViewController(locations: locations) { url in
            url == slow ? delayed : MarkdownUIDocument(fileURL: url)
        }
        split.openDocument(slow)
        let abandoned = try XCTUnwrap(split.openEditor(for: slow))
        abandoned.loadViewIfNeeded()
        abandoned.viewWillAppear(false)
        try await waitFor { delayed.readIsPending }
        split.openDocument(next)
        let current = try XCTUnwrap(split.openEditor(for: next))
        current.loadViewIfNeeded()
        current.viewWillAppear(false)
        try await waitFor { current.controller.source == "Already here" }
        XCTAssertEqual(EditorPreferenceStore.lastOpenedDocument, try reference(next))
        delayed.finishReading()
        let closed = await withCheckedContinuation { continuation in
            abandoned.flushAndCloseDocument { continuation.resume(returning: $0) }
        }
        XCTAssertTrue(closed)
        XCTAssertEqual(abandoned.controller.source, "")
        XCTAssertIdentical(split.openEditor(for: next), current)
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
    }

    func testRapidSwitchUsesLastDestinationAndDisconnectCancelsPendingOpen() async throws {
        let previousPath = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previousPath }
        let urls = try ["first", "second", "third"].map(file)
        let split = WorkspaceSplitViewController(locations: locations)
        split.openDocument(urls[0])
        let original = try XCTUnwrap(split.openEditor(for: urls[0]))
        original.loadViewIfNeeded()
        original.viewWillAppear(false)
        try await waitFor { original.controller.source == "first" }
        split.openDocument(urls[1])
        split.openDocument(urls[2])
        try await waitFor { split.currentOpenDocumentURL == urls[2] }
        let last = try XCTUnwrap(split.openEditor(for: urls[2]))
        last.loadViewIfNeeded()
        last.viewWillAppear(false)
        try await waitFor { last.controller.source == "third" }
        split.openDocument(urls[0])
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
        XCTAssertEqual(EditorPreferenceStore.lastOpenedDocument, try reference(urls[2]))
    }

    func testSearchUsesTheLatestRequestAndTheLiveDocumentWithoutMovingTheCaret() async throws {
        let previous = EditorPreferenceStore.lastOpenedDocument
        defer { EditorPreferenceStore.lastOpenedDocument = previous }
        let url = try file("Old match\r\n\r\n## Café 📝\r\n\r\nBody.")
        let delayed = DelayedReadDocument(fileURL: url)
        let split = WorkspaceSplitViewController { _ in delayed }
        split.openDocument(url, revealing: .searchResult("Old"))
        let host = try XCTUnwrap(split.openEditor(for: url))
        host.loadViewIfNeeded()
        host.viewWillAppear(false)
        host.viewDidAppear(false)
        try await waitFor { delayed.readIsPending }
        split.openDocument(url, revealing: .searchResult("cafe"))
        delayed.finishReading()
        let editor = host.controller
        try await waitFor { !editor.source.isEmpty }
        XCTAssertEqual(editor.outlineLocation, (editor.source as NSString).range(of: "Café").location)
        XCTAssertEqual(editor.textView.selectedRange, NSRange(location: 0, length: 0))

        let revised = "📝 中文\n\n" + editor.source
        editor.source = revised
        let caret = NSRange(location: 3, length: 2)
        editor.textView.selectedRange = caret
        split.openDocument(url, revealing: .searchResult("CAFÉ"))
        let location = (revised as NSString).range(of: "Café").location
        XCTAssertIdentical(split.openEditor(for: url), host)
        XCTAssertEqual(editor.outlineLocation, location)
        split.openDocument(url, revealing: .searchResult("Removed from the live document"))
        XCTAssertEqual(editor.outlineLocation, location)
        XCTAssertEqual(editor.source, revised)
        XCTAssertEqual(editor.textView.selectedRange, caret)
        XCTAssertFalse(editor.textView.isFirstResponder)
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
    }
}

private final class FailsFirstCloseDocument: MarkdownUIDocument {
    private var failNextClose = true

    override func close(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        if failNextClose {
            failNextClose = false
            completionHandler?(false)
        } else {
            super.close(completionHandler: completionHandler)
        }
    }
}

private final class DelayedReadDocument: MarkdownUIDocument {
    private var pending: (@Sendable (Bool) -> Void)?

    var readIsPending: Bool { pending != nil }

    override func open(completionHandler: (@Sendable (Bool) -> Void)? = nil) {
        pending = completionHandler
    }

    func finishReading() {
        let completion = pending
        pending = nil
        super.open(completionHandler: completion)
    }
}

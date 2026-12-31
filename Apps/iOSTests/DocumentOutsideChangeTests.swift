import XCTest
@testable import HiMarkdowniOS

/// Someone else writes into a file that is open here: another device, another app, or
/// another window. What was typed here and what was written there both survive.
@MainActor
final class DocumentOutsideChangeTests: XCTestCase {
    private let text = "# Plan\n\nBuy bread.\n\nCall the harbor.\n"
    private var root: URL!
    private var locations: OutsideLocations!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        locations = OutsideLocations(defaults: try XCTUnwrap(UserDefaults(suiteName: "test.\(UUID().uuidString)")))
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func file(_ name: String = "Plan.md", _ contents: String? = nil) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data((contents ?? text).utf8).write(to: url)
        return url
    }

    private func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    private func waitFor(
        _ seconds: Double = 10, _ line: UInt = #line, _ condition: () -> Bool
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition() {
            if ContinuousClock.now > deadline { XCTFail("did not happen in \(seconds) s", line: line); return }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func open(_ url: URL) async throws -> (WorkspaceSplitViewController, EditorViewController) {
        let split = WorkspaceSplitViewController(locations: locations)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = split
        window.isHidden = false
        addTeardownBlock { @MainActor in
            split.closeCurrentDocument()
            window.isHidden = true
        }
        split.openDocument(url)
        let editor = try XCTUnwrap(split.openEditor(for: url))
        editor.loadViewIfNeeded()
        editor.viewWillAppear(false)
        try await waitFor { editor.isDocumentReady }
        return (split, editor)
    }

    private func change(_ old: String, to new: String, in editor: EditorViewController) {
        let range = (editor.controller.source as NSString).range(of: old)
        editor.controller.apply(
            replacementRange: range, replacementString: new,
            selectedAfter: NSRange(location: range.location + (new as NSString).length, length: 0)
        )
    }

    /// Writes as another app or a sync service does.
    private func writeElsewhere(
        _ text: String, to url: URL, _ options: NSFileCoordinator.WritingOptions = []
    ) async throws {
        try await Task.detached {
            var failure: NSError?
            var result = Result<Void, any Error>.success(())
            NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &failure) { place in
                result = Result { try Data(text.utf8).write(to: place, options: .atomic) }
            }
            if let failure { throw failure }
            try result.get()
        }.value
    }

    private func question(_ split: WorkspaceSplitViewController) -> UIAlertController? {
        split.presentedViewController as? UIAlertController
    }

    // MARK: - The text

    func testAChangeShowsAndTheCaretStaysAtItsWord() async throws {
        let url = try file(), (_, editor) = try await open(url)
        let caret = (text as NSString).range(of: "harbor").location
        editor.controller.textView.selectedRange = NSRange(location: caret, length: 0)
        try await writeElsewhere(text.replacingOccurrences(of: "Buy bread.", with: "Buy bread and milk."), to: url)
        try await waitFor { editor.controller.source.contains("and milk") }
        XCTAssertFalse(editor.document.hasUnsavedChanges)
        let after = editor.controller.textView.selectedRange.location
        XCTAssertTrue((editor.controller.source as NSString).substring(from: after).hasPrefix("harbor"))
    }

    func testTypingAndAChangeToAnotherLineComeTogether() async throws {
        let url = try file(), (split, editor) = try await open(url)
        change("harbor", to: "harbor office", in: editor)
        try await writeElsewhere(text.replacingOccurrences(of: "bread", with: "rye bread"), to: url)
        let both = "# Plan\n\nBuy rye bread.\n\nCall the harbor office.\n"
        try await waitFor { editor.controller.source == both }
        try await waitFor { self.read(url) == both }
        XCTAssertNil(split.presentedViewController)
    }

    /// Nobody told the app about this change, so only the look before writing finds it.
    func testSavingNeverReplacesAChangeNobodyToldAbout() async throws {
        let url = try file(), (_, editor) = try await open(url)
        try Data(text.replacingOccurrences(of: "bread", with: "rye bread").utf8).write(to: url)
        change("harbor", to: "harbor office", in: editor)
        let isSaved = await editor.saveNow()
        XCTAssertTrue(isSaved)
        XCTAssertEqual(read(url), "# Plan\n\nBuy rye bread.\n\nCall the harbor office.\n")
        XCTAssertEqual(editor.controller.source, read(url))
    }

    func testAChangeMadeInTheBackgroundShowsOnReturn() async throws {
        let url = try file(), (_, editor) = try await open(url)
        try Data("Written on the Mac".utf8).write(to: url)
        NotificationCenter.default.post(
            name: UIApplication.willEnterForegroundNotification, object: UIApplication.shared
        )
        try await waitFor { editor.controller.source == "Written on the Mac" }
        XCTAssertEqual(read(url), "Written on the Mac")
    }

    func testTwoWindowsWithTheSameDocumentKeepWhatWasTypedInEach() async throws {
        let url = try file(), (_, first) = try await open(url), (_, second) = try await open(url)
        change("bread", to: "rye bread", in: first)
        change("harbor", to: "harbor office", in: second)
        let both = "# Plan\n\nBuy rye bread.\n\nCall the harbor office.\n"
        try await waitFor { first.controller.source == both && second.controller.source == both }
        try await waitFor { self.read(url) == both }
    }

    /// Another window can write between the save here and the moment in which `UIDocument`
    /// notes the date of the file. It then takes the file for its own.
    func testAChangeShowsAlthoughTheDateOfTheFileIsKnown() async throws {
        let url = try file(), (_, editor) = try await open(url)
        try Data("Written in the other window".utf8).write(to: url)
        editor.document.fileModificationDate = try FileManager.default
            .attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        editor.document.presentedItemDidChange()
        try await waitFor { editor.controller.source == "Written in the other window" }
        XCTAssertFalse(editor.document.hasUnsavedChanges)
    }

    // MARK: - The same lines

    func testTheSameLineIsAskedAboutAndNothingIsWrittenBefore() async throws {
        let url = try file(), (split, editor) = try await open(url)
        let theirs = text.replacingOccurrences(of: "bread", with: "rye bread")
        change("bread", to: "bread and butter", in: editor)
        try await writeElsewhere(theirs, to: url)
        try await waitFor { self.question(split) != nil }
        XCTAssertEqual(question(split)?.actions.count, 3, "there is no later for text that is not saved")
        change("harbor", to: "harbor office", in: editor)
        let isSaved = await editor.saveNow()
        XCTAssertFalse(isSaved)
        XCTAssertEqual(read(url), theirs)
        XCTAssertTrue(editor.controller.source.contains("bread and butter"))

        let versions = await editor.document.otherVersions()
        try await editor.settle(.both, try XCTUnwrap(versions))
        XCTAssertEqual(read(url), editor.controller.source)
        XCTAssertEqual(read(root.appendingPathComponent("Plan 2.md")), theirs)
        change("office", to: "office at nine", in: editor)
        let isSavedAfterwards = await editor.saveNow()
        XCTAssertTrue(isSavedAfterwards)
    }

    func testClosingWithoutAnAnswerKeepsBoth() async throws {
        let url = try file(), (split, editor) = try await open(url)
        change("bread", to: "bread and butter", in: editor)
        try Data(text.replacingOccurrences(of: "bread", with: "rye bread").utf8).write(to: url)
        split.closeCurrentDocument()
        try await waitFor { split.currentOpenDocumentURL == nil }
        XCTAssertEqual(read(url), text.replacingOccurrences(of: "bread", with: "bread and butter"))
        XCTAssertEqual(
            read(root.appendingPathComponent("Plan 2.md")), text.replacingOccurrences(of: "bread", with: "rye bread")
        )
    }

    // MARK: - Files that go away

    func testAFileThatAnotherAppReplacesStaysOpen() async throws {
        for hasTyped in [false, true] {
            let url = try file("Plan \(hasTyped).md"), (split, editor) = try await open(url)
            try locations.add(url)
            if hasTyped { change("harbor", to: "harbor office", in: editor) }
            try await writeElsewhere(text.replacingOccurrences(of: "bread", with: "rye bread"), to: url, .forReplacing)
            try await waitFor { editor.controller.source.contains("rye bread") }
            XCTAssertEqual(editor.controller.source.contains("harbor office"), hasTyped)
            XCTAssertNotNil(split.currentOpenDocumentURL)
            XCTAssertNil(split.presentedViewController)
            XCTAssertEqual(locations.files.count, hasTyped ? 2 : 1)
        }
    }

    func testRenamingAnotherNoteToTheOpenNameChangesNothing() async throws {
        let url = try file(), (split, editor) = try await open(url)
        let draft = MyFilesItem(url: try file("Draft.md", "Draft"), isDirectory: false, modifiedDate: .now, size: 5)
        let result = await Task.detached { Result { try MyFilesStore().rename(draft, to: "Plan") } }.value
        XCTAssertThrowsError(try result.get())
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNotNil(split.currentOpenDocumentURL)
        XCTAssertEqual(editor.controller.source, text)
        XCTAssertEqual(read(url), text)
    }

    func testOverwritingAFileTheDocumentNeverReadPreservesBothCopies() throws {
        let url = try file()
        let document = MarkdownUIDocument(fileURL: url)
        document.source = "Pending draft"
        XCTAssertThrowsError(
            try document.writeContents(Data(document.source.utf8), safelyTo: url, for: .forOverwriting)
        )
        XCTAssertEqual(read(url), text)
        XCTAssertEqual(document.source, "Pending draft")
    }

    func testAnOverwriteThatCannotCheckTheExistingFileKeepsTheDraft() throws {
        let url = try file()
        let document = MarkdownUIDocument(fileURL: url)
        try document.load(fromContents: Data(text.utf8), ofType: nil)
        document.source = "Updated here"
        try FileManager.default.removeItem(at: url)
        XCTAssertThrowsError(
            try document.writeContents(Data(document.source.utf8), safelyTo: url, for: .forOverwriting)
        )
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(document.source, "Updated here")
    }

    func testRecreatingAMissingDocumentCannotOverwriteAFileThatReturned() throws {
        let url = try file()
        let document = MarkdownUIDocument(fileURL: url)
        try document.load(fromContents: Data(text.utf8), ofType: nil)
        document.source = "Updated here"
        try Data("Written elsewhere".utf8).write(to: url)
        XCTAssertThrowsError(try document.writeContents(Data(document.source.utf8), safelyTo: url, for: .forCreating))
        XCTAssertEqual(read(url), "Written elsewhere")
        XCTAssertEqual(document.source, "Updated here")
    }

    func testADocumentDeletedInTheBackgroundStaysDeleted() async throws {
        let url = try file(), (split, _) = try await open(url)
        try FileManager.default.removeItem(at: url)
        NotificationCenter.default.post(
            name: UIApplication.willEnterForegroundNotification, object: UIApplication.shared
        )
        try await waitFor { split.currentOpenDocumentURL == nil }
        try await waitFor { self.question(split) != nil }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(read(url))
    }

    func testTypedTextGoesIntoANewFileWhenTheOldOneDisappeared() async throws {
        let url = try file(), (split, editor) = try await open(url)
        try FileManager.default.removeItem(at: url)
        change("harbor", to: "harbor office", in: editor)
        try await waitFor { self.read(url)?.contains("harbor office") == true }
        XCTAssertNil(split.presentedViewController)
    }

    func testAFolderThatDisappearedIsReportedOnce() async throws {
        let folder = root.appendingPathComponent("Trip")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = try file("Trip/Plan.md"), (split, editor) = try await open(url)
        try FileManager.default.removeItem(at: folder)
        change("harbor", to: "harbor office", in: editor)
        try await waitFor { self.question(split) != nil }
        XCTAssertEqual(question(split)?.actions.count, 2, "the text can go to My Files")
        split.dismiss(animated: false)
        change("office", to: "office at nine", in: editor)
        try await Task.sleep(for: .milliseconds(2600))
        XCTAssertNil(split.presentedViewController)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let isSaved = await editor.saveNow()
        XCTAssertTrue(isSaved)
        XCTAssertEqual(read(url), editor.controller.source)
    }

    // MARK: - When it is written

    func testTextIsWrittenSoonAndAlsoWhileSomeoneKeepsTyping() async throws {
        let url = try file(), (_, editor) = try await open(url)
        change("harbor", to: "harbor office", in: editor)
        try await waitFor(4) { self.read(url)?.contains("harbor office") == true }

        // Saving during sustained typing has a deadline of its own, independent of the setup timeout.
        let start = ContinuousClock.now
        var typed = 0
        let firstEdits = "word 3 word 2 word 1"
        while read(url)?.contains(firstEdits) != true, ContinuousClock.now - start < .seconds(13) {
            typed += 1
            change("Plan", to: "Plan word \(typed)", in: editor)
            try await Task.sleep(for: .milliseconds(400))
        }
        XCTAssertEqual(read(url)?.contains(firstEdits), true, "typing without a pause was never saved")
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(13), "autosave missed its deadline")
    }

    /// The copy has to wait until the open document has written its text, which needs the
    /// main thread. Copying on the main thread stopped the app for good.
    func testDuplicatingTheOpenDocumentCopiesWhatIsOnScreen() async throws {
        let url = try file(), (split, editor) = try await open(url)
        change("harbor", to: "harbor office", in: editor)
        split.rootBrowser.duplicate(MyFilesItem(url: url, isDirectory: false, modifiedDate: .now, size: 1))
        let copy = root.appendingPathComponent("Plan 2.md")
        try await waitFor { FileManager.default.fileExists(atPath: copy.path) }
        try await waitFor { self.read(copy)?.contains("harbor office") == true }
    }
}

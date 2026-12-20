import AppKit
import Synchronization
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownLocalImageAccessTests: XCTestCase {
    func testFileOnlyPermissionDenialIsReportedAndOpeningFolderRefreshesBothImages() async throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appendingPathComponent("水位.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: imageURL)
        @Sendable func setImagePermissions(_ mode: Int) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: imageURL.path)
        }
        try setImagePermissions(0)
        defer { try? setImagePermissions(0o600) }
        let source = "![Block chart](./水位.png)\n\nBefore ![Inline chart](./%E6%B0%B4%E4%BD%8D.png) after."
        let blockAlt = (source as NSString).range(of: "Block chart").location
        let inlineAlt = (source as NSString).range(of: "Inline chart").location
        let scope = Mutex((starts: 0, stops: 0))
        let access = LocalImageFileReader(
            startAccessing: { url in
                XCTAssertEqual(url, folder)
                scope.withLock { $0.starts += 1 }
                do {
                    try setImagePermissions(0o600)
                    return true
                } catch {
                    XCTFail(error.localizedDescription)
                    return false
                }
            },
            stopAccessing: { url in
                XCTAssertEqual(url, folder)
                scope.withLock { $0.stops += 1 }
                do { try setImagePermissions(0) }
                catch { XCTFail(error.localizedDescription) }
            }
        )
        let container = MarkdownTextViewContainer(localImageReader: access)
        container.documentURL = folder.appendingPathComponent("Example.md")
        container.installDocumentSession(UUID())
        container.updateText(source)

        try await waitForLocalImageRender { container.localImages.reportedDenial }
        XCTAssertTrue(container.localImages.reportedDenial)
        XCTAssertNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: blockAlt, effectiveRange: nil))
        XCTAssertNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: inlineAlt, effectiveRange: nil))

        container.textView.setSelectedRange(NSRange(location: inlineAlt, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(container.localImages.reportedDenial)
        XCTAssertNotNil(container.sourceTextStorage.attribute(
            .hiMarkdownImageNeedsFolderAccess, at: inlineAlt, effectiveRange: nil
        ))

        // Startup restoration and Open Folder deliver the resolved resource
        // after the document may already have completed its first render.
        container.workspaceImageAccess = WorkspaceImageAccess(folderURL: folder, revision: 1)
        container.applyMarkdownRendering(preservingSelection: true)

        try await waitForLocalImageRender {
            container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: blockAlt, effectiveRange: nil) != nil
        }
        XCTAssertFalse(container.localImages.reportedDenial)
        // A focused inline image keeps its source editable after permission is granted.
        XCTAssertNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: inlineAlt, effectiveRange: nil))
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let preview = try XCTUnwrap(container.sourceTextStorage.attribute(
            .hiMarkdownImagePreview, at: blockAlt, effectiveRange: nil
        ) as? MarkdownImagePreview)
        XCTAssertNotNil(container.sourceTextStorage.attribute(
            .hiMarkdownImagePreview,
            at: inlineAlt,
            effectiveRange: nil
        ))
        let counts = scope.withLock { $0 }
        XCTAssertGreaterThan(counts.starts, 0)
        XCTAssertEqual(counts.starts, counts.stops)
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: imageURL.path))
        // The preview can still perform a late decode after the grant stopped.
        var frame = NSRect(origin: .zero, size: preview.image.size)
        XCTAssertNotNil(preview.image.cgImage(forProposedRect: &frame, context: nil, hints: nil))

        container.workspaceImageAccess = nil
        container.applyMarkdownRendering(preservingSelection: true)
        try await waitForLocalImageRender { container.localImages.reportedDenial }
        XCTAssertTrue(container.localImages.reportedDenial)
    }

    func testOpeningAStandaloneNoteRestoresItsExternalImageFolder() async throws {
        let root = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("Notes", isDirectory: true)
        let images = root.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
        let imageURL = images.appendingPathComponent("Chart.png")
        let bytes = try makeMarkdownTextViewPNGImage(size: NSSize(width: 26, height: 19))
        try bytes.write(to: imageURL)
        @Sendable func setPermissions(_ mode: Int) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: imageURL.path)
        }
        try setPermissions(0)
        defer { try? setPermissions(0o600) }
        let suite = "HiMarkdownTests.AssetFolder.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let bookmarks = SecurityScopedBookmarkStore(userDefaults: defaults, resolveBookmarkData: { _ in
            ResolvedSecurityScopedBookmark(url: images, isStale: false)
        })
        let scope = Mutex((failNextStart: false, starts: [URL](), stops: [URL]()))
        let access = LocalImageFileReader(
            startAccessing: { url in
                scope.withLock { state in
                    if state.failNextStart {
                        state.failNextStart = false
                        return false
                    }
                    state.starts.append(url)
                    return (try? setPermissions(0o600)) != nil
                }
            },
            stopAccessing: { url in
                scope.withLock { state in
                    state.stops.append(url)
                    try? setPermissions(0)
                }
            }
        )
        let source = "# Survey\n\n![Chart](../Images/Chart.png)"
        let range = (source as NSString).range(of: "Chart")
        let container = MarkdownTextViewContainer(localImageReader: access)
        container.localImages.bookmarks = bookmarks
        container.documentURL = notes.appendingPathComponent("Survey.md")
        container.installDocumentSession(UUID())
        container.updateText(source)

        try await waitForLocalImageRender { container.localImages.deniedImageFolder == images.standardizedFileURL }
        XCTAssertTrue(scope.withLock { $0.starts.isEmpty })

        let nextSessionID = UUID()
        container.installDocumentSession(nextSessionID)
        container.updateText(source)
        try await waitForLocalImageRender {
            container.localImages.reportedSessionID == nextSessionID
                && container.localImages.deniedImageFolder == images.standardizedFileURL
        }
        XCTAssertEqual(container.localImages.reportedSessionID, nextSessionID)
        XCTAssertEqual(container.localImages.deniedImageFolder, images.standardizedFileURL)

        bookmarks.remember(Data([1]), for: images)
        scope.withLock { $0.failNextStart = true }
        container.workspaceImageAccess = WorkspaceImageAccess(folderURL: images, revision: 1)
        container.applyMarkdownRendering(preservingSelection: true)
        try await waitForLocalImageRender {
            container.sourceTextStorage
                .attribute(.hiMarkdownImagePreview, at: range.location, effectiveRange: nil) != nil
        }
        XCTAssertFalse(scope.withLock { $0.failNextStart })
        XCTAssertNil(container.localImages.deniedImageFolder)
        XCTAssertNotNil(container.sourceTextStorage.attribute(
            .hiMarkdownImagePreview,
            at: range.location,
            effectiveRange: nil
        ))
        let reopened = MarkdownTextViewContainer(localImageReader: access)
        reopened.localImages.bookmarks = bookmarks
        reopened.documentURL = notes.appendingPathComponent("Survey.md")
        reopened.updateText(source)
        try await waitForLocalImageRender {
            reopened.sourceTextStorage
                .attribute(.hiMarkdownImagePreview, at: range.location, effectiveRange: nil) != nil
        }

        XCTAssertNil(reopened.workspaceImageAccess)
        XCTAssertNil(reopened.localImages.deniedImageFolder)
        XCTAssertNotNil(reopened.sourceTextStorage.attribute(
            .hiMarkdownImagePreview,
            at: range.location,
            effectiveRange: nil
        ))
        let exportAccess = SecurityScopedFileAccess(
            startAccessing: access.startAccessing,
            stopAccessing: access.stopAccessing
        )
        XCTAssertEqual(
            MarkdownExportImageScope.readAsset(at: imageURL, bookmarkStore: bookmarks, fileAccess: exportAccess),
            bytes
        )
        let counts = scope.withLock { $0 }
        XCTAssertEqual(counts.starts, counts.stops)
        XCTAssertFalse(counts.starts.isEmpty)
        XCTAssertTrue(counts.starts.allSatisfy { $0 == images })
    }

    func testMissingAndRemoteImagesDoNotSuggestOpeningTheFolder() async throws {
        let container = MarkdownTextViewContainer()
        container.documentURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("Note.md")
        container.updateText("![missing](does-not-exist.png)\n\n![remote](https://example.invalid/image.png)")
        try await waitForLocalImageRender { container.localImages.requests.isEmpty }

        XCTAssertFalse(container.localImages.reportedDenial)
    }

    func testSlowImageReadLeavesEditingResponsiveAndCannotPaintTheNextTab() async throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let releaseFirstRead = DispatchSemaphore(value: 0)
        defer { releaseFirstRead.signal() }
        let reads = Mutex((started: 0, firstFinished: false))
        let reader = LocalImageFileReader(read: { _, _ in
            XCTAssertFalse(Thread.isMainThread)
            let count = reads.withLock { state in
                state.started += 1
                return state.started
            }
            if count == 1 {
                _ = releaseFirstRead.wait(timeout: .now() + 4)
                reads.withLock { $0.firstFinished = true }
            }
            let size = NSSize(width: count == 1 ? 20 : 60, height: 20)
            return .resolved(.image(NSImage(size: size)), signature: nil)
        })
        let container = MarkdownTextViewContainer(localImageReader: reader)
        container.installDocumentSession(UUID())
        container.documentURL = folder.appendingPathComponent("Old.md")
        let original = "# Old note\n\n![Chart](chart.png)\n\nEdit here."
        container.updateText(original)
        try await waitForLocalImageRender { reads.withLock { $0.started == 1 } }
        XCTAssertFalse(reads.withLock { $0.firstFinished })

        let view = container.textView
        let end = NSRange(location: original.utf16.count, length: 0)
        view.setSelectedRange(end)
        view.insertText("!", replacementRange: end)
        XCTAssertEqual(view.string, original + "!")
        XCTAssertFalse(reads.withLock { $0.firstFinished })

        container.installDocumentSession(UUID())
        container.documentURL = folder.appendingPathComponent("New.md")
        let replacement = "# New note\n\n![Chart](chart.png)"
        container.updateText(replacement)
        let alt = (replacement as NSString).range(of: "Chart").location
        func previewWidth() -> CGFloat? {
            (container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: alt, effectiveRange: nil)
                as? MarkdownImagePreview)?.image.size.width
        }
        try await waitForLocalImageRender { previewWidth() == 60 }
        XCTAssertFalse(reads.withLock { $0.firstFinished })
        releaseFirstRead.signal()
        try await waitForLocalImageRender { reads.withLock { $0.firstFinished } }
        XCTAssertEqual(view.string, replacement)
        XCTAssertEqual(previewWidth(), 60)
        XCTAssertEqual(reads.withLock { $0.started }, 2)
    }

    func testExplicitPreviewRefreshDetectsAnAtomicallyReplacedLocalImage() async throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("chart.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 20, height: 20)).write(to: url)
        let container = MarkdownTextViewContainer()
        container.documentURL = folder.appendingPathComponent("Note.md")
        let source = "# Note\n\n![Chart](chart.png)"
        container.updateText(source)
        let alt = (source as NSString).range(of: "Chart").location
        func previewWidth() -> CGFloat? {
            (container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: alt, effectiveRange: nil)
                as? MarkdownImagePreview)?.image.size.width
        }
        try await waitForLocalImageRender { previewWidth() == 20 }
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 60, height: 20)).write(to: url, options: .atomic)
        container.refreshRenderedPreviews()
        try await waitForLocalImageRender { previewWidth() == 60 }
        XCTAssertEqual(container.textView.string, source)
    }

    func testExportHoldsTheRememberedEnclosingFolderEvenAfterRestart() throws {
        let suite = "HiMarkdownTests.ImageScopes.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let folder = URL(fileURLWithPath: "/fixture/Notes", isDirectory: true)
        let note = folder.appendingPathComponent("Travel/Journal.md")
        let renamedFolder = URL(fileURLWithPath: "/fixture/Archive", isDirectory: true)
        let store = SecurityScopedBookmarkStore(userDefaults: defaults, resolveBookmarkData: { bytes in
            ResolvedSecurityScopedBookmark(url: bytes == Data([1]) ? folder : renamedFolder, isStale: false)
        })
        store.remember(Data([1]), for: folder)
        store.remember(Data([2]), for: note.deletingLastPathComponent())

        var active: [URL] = []
        let fileAccess = SecurityScopedFileAccess(
            startAccessing: { url in
                active.append(url)
                return true
            },
            stopAccessing: { url in
                XCTAssertEqual(active.popLast(), url)
            }
        )
        MarkdownExportImageScope.holdingDocumentScope(for: note, bookmarkStore: store, fileAccess: fileAccess) {
            XCTAssertEqual(active, [note, folder])
        }
        XCTAssertTrue(active.isEmpty)
    }

    func testExportRetainsTheWorkspaceGrantAfterSavingOutsideIt() throws {
        let suite = "HiMarkdownTests.ExportWorkspace.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SecurityScopedBookmarkStore(userDefaults: defaults)
        let workspace = URL(fileURLWithPath: "/fixture/Original", isDirectory: true)
        let copy = URL(fileURLWithPath: "/fixture/Destination/Copied.md")
        var active: [URL] = []
        let fileAccess = SecurityScopedFileAccess(
            startAccessing: { url in
                active.append(url)
                return true
            },
            stopAccessing: { url in
                XCTAssertEqual(active.popLast(), url)
            }
        )

        MarkdownExportImageScope.holdingDocumentScope(
            for: copy, workspaceFolderURL: workspace, bookmarkStore: store, fileAccess: fileAccess
        ) {
            XCTAssertEqual(active, [copy, workspace])
        }
        XCTAssertTrue(active.isEmpty)
    }

    func testWorkspaceGrantOnlyWrapsFilesInsideTheChosenFolder() {
        let root = URL(fileURLWithPath: "/fixture/Notes", isDirectory: true)
        let access = WorkspaceImageAccess(folderURL: root, revision: 1)

        XCTAssertTrue(access.contains(root.appendingPathComponent("Images/Map.png")))
        XCTAssertFalse(access.contains(URL(fileURLWithPath: "/fixture/Notes archive/Map.png")))
        XCTAssertFalse(access.contains(root.appendingPathComponent("../Map.png")))
    }
}

@MainActor
func waitForLocalImageRender(
    file: StaticString = #filePath,
    line: UInt = #line,
    _ condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !condition(), ContinuousClock.now < deadline {
        try await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertTrue(condition(), "Local image render did not settle", file: file, line: line)
}

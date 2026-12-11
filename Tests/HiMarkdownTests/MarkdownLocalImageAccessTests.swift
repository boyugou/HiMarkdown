import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

@MainActor
final class MarkdownLocalImageAccessTests: XCTestCase {
    func testFileOnlyPermissionDenialIsReportedAndOpeningFolderRefreshesBothImages() throws {
        let folder = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let imageURL = folder.appendingPathComponent("水位.png")
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16)).write(to: imageURL)
        func setImagePermissions(_ mode: Int) throws {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: imageURL.path)
        }
        try setImagePermissions(0)
        defer { try? setImagePermissions(0o600) }
        let source = "![Block chart](./水位.png)\n\nBefore ![Inline chart](./%E6%B0%B4%E4%BD%8D.png) after."
        let blockAlt = (source as NSString).range(of: "Block chart").location
        let inlineAlt = (source as NSString).range(of: "Inline chart").location
        var readsInsideFolderScope = 0
        var balancedStops = 0
        let access = SecurityScopedFileAccess(
            startAccessing: { url in
                XCTAssertEqual(url, folder)
                readsInsideFolderScope += 1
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
                balancedStops += 1
                do { try setImagePermissions(0) }
                catch { XCTFail(error.localizedDescription) }
            }
        )
        let container = MarkdownTextViewContainer(localImageFileAccess: access)
        container.documentURL = folder.appendingPathComponent("Example.md")
        container.installDocumentSession(UUID())
        container.updateText(source)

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

        XCTAssertFalse(container.localImages.reportedDenial)
        // A focused inline image keeps its source editable after permission is granted.
        XCTAssertNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: inlineAlt, effectiveRange: nil))
        container.textView.setSelectedRange(NSRange(location: (source as NSString).length, length: 0))
        container.applyMarkdownRendering(preservingSelection: true)
        let preview = try XCTUnwrap(container.sourceTextStorage.attribute(
            .hiMarkdownImagePreview, at: blockAlt, effectiveRange: nil
        ) as? MarkdownImagePreview)
        XCTAssertNotNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: inlineAlt, effectiveRange: nil))
        XCTAssertGreaterThan(readsInsideFolderScope, 0)
        XCTAssertEqual(readsInsideFolderScope, balancedStops)
        XCTAssertFalse(FileManager.default.isReadableFile(atPath: imageURL.path))
        // The preview can still perform a late decode after the grant stopped.
        var frame = NSRect(origin: .zero, size: preview.image.size)
        XCTAssertNotNil(preview.image.cgImage(forProposedRect: &frame, context: nil, hints: nil))

        container.workspaceImageAccess = nil
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(container.localImages.reportedDenial)
    }

    func testOpeningAStandaloneNoteRestoresItsExternalImageFolder() throws {
        let root = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let notes = root.appendingPathComponent("Notes", isDirectory: true)
        let images = root.appendingPathComponent("Images", isDirectory: true)
        try FileManager.default.createDirectory(at: notes, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: false)
        let imageURL = images.appendingPathComponent("Chart.png")
        let bytes = try makeMarkdownTextViewPNGImage(size: NSSize(width: 26, height: 19))
        try bytes.write(to: imageURL)
        func setPermissions(_ mode: Int) throws {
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
        var folderNeedsFreshScope = false
        var attemptedOldScope = false
        var started: [URL] = []
        var stopped: [URL] = []
        let access = SecurityScopedFileAccess(
            startAccessing: { url in
                if folderNeedsFreshScope, !attemptedOldScope {
                    attemptedOldScope = true
                    return false
                }
                started.append(url)
                return (try? setPermissions(0o600)) != nil
            },
            stopAccessing: { url in
                stopped.append(url)
                try? setPermissions(0)
            }
        )
        let source = "# Survey\n\n![Chart](../Images/Chart.png)"
        let range = (source as NSString).range(of: "Chart")
        let container = MarkdownTextViewContainer(localImageFileAccess: access)
        container.localImages.bookmarks = bookmarks
        container.documentURL = notes.appendingPathComponent("Survey.md")
        container.installDocumentSession(UUID())
        container.updateText(source)

        XCTAssertEqual(container.localImages.deniedImageFolder, images.standardizedFileURL)
        XCTAssertTrue(started.isEmpty)

        let nextSessionID = UUID()
        container.installDocumentSession(nextSessionID)
        container.updateText(source)
        XCTAssertEqual(container.localImages.reportedSessionID, nextSessionID)
        XCTAssertEqual(container.localImages.deniedImageFolder, images.standardizedFileURL)

        bookmarks.remember(Data([1]), for: images)
        folderNeedsFreshScope = true
        container.workspaceImageAccess = WorkspaceImageAccess(folderURL: images, revision: 1)
        container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertTrue(attemptedOldScope)
        XCTAssertNil(container.localImages.deniedImageFolder)
        folderNeedsFreshScope = false
        XCTAssertNotNil(container.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: range.location, effectiveRange: nil))
        let reopened = MarkdownTextViewContainer(localImageFileAccess: access)
        reopened.localImages.bookmarks = bookmarks
        reopened.documentURL = notes.appendingPathComponent("Survey.md")
        reopened.updateText(source)

        XCTAssertNil(reopened.workspaceImageAccess)
        XCTAssertNil(reopened.localImages.deniedImageFolder)
        XCTAssertNotNil(reopened.sourceTextStorage.attribute(.hiMarkdownImagePreview, at: range.location, effectiveRange: nil))
        XCTAssertEqual(MarkdownExportImageScope.readAsset(at: imageURL, bookmarkStore: bookmarks, fileAccess: access), bytes)
        XCTAssertEqual(started, stopped)
        XCTAssertFalse(started.isEmpty)
        XCTAssertTrue(started.allSatisfy { $0 == images })
    }

    func testMissingAndRemoteImagesDoNotSuggestOpeningTheFolder() {
        let container = MarkdownTextViewContainer()
        container.documentURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("Note.md")
        container.updateText("![missing](does-not-exist.png)\n\n![remote](https://example.invalid/image.png)")

        XCTAssertFalse(container.localImages.reportedDenial)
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

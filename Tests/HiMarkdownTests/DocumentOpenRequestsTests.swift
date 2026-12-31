import os
import XCTest
@testable import HiMarkdown

@MainActor
final class DocumentOpenRequestsTests: XCTestCase {
    func testOpeningAChangedSearchResultRechecksTheReadLimit() async throws {
        let root = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("Field.md")
        try Data("Sea".utf8).write(to: file)
        let files = WorkspaceSearchInput(accessURL: root, files: [file], openTexts: [:])
        let match = try XCTUnwrap(WorkspaceSearch.search(query: "Sea", input: files).first?.matches.first)
        try Data("Sea and sky".utf8).write(to: file)
        let requests = DocumentOpenRequests()
        var result: DocumentOpenResult?
        requests.open([match.fileURL], workspace: .init(folder: root, maxBytes: 3)) { results, _ in
            result = results.first
        }
        await requests.waitUntilIdle()
        let response = try XCTUnwrap(result)
        XCTAssertNotNil(response.alert)
        XCTAssertNil(response.document)
        XCTAssertNil(response.recentLocation)
        XCTAssertEqual(try Data(contentsOf: file), Data("Sea and sky".utf8))
    }

    func testMovingAnAncestorUpdatesTheFolderGrantWhenRestartingARead() async throws {
        let root = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let before = root.appendingPathComponent("Notes", isDirectory: true)
        let after = root.appendingPathComponent("Archive", isDirectory: true)
        let folder = before.appendingPathComponent("Drafts", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let grant = after.appendingPathComponent("Drafts", isDirectory: true)
        let file = folder.appendingPathComponent("Plan.md", isDirectory: false)
        let started = expectation(description: "Original read started")
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }

        let requests = DocumentOpenRequests { url, workspace in
            XCTAssertEqual(workspace?.maxBytes, 200)
            if url == file {
                started.fulfill()
                _ = release.wait(timeout: .now() + 10)
            } else {
                XCTAssertEqual(workspace?.folder, grant)
                XCTAssertEqual(url.path, grant.appendingPathComponent("Plan.md").path)
            }
            return Self.opened(url)
        }
        requests.open([file], workspace: .init(folder: folder, maxBytes: 200)) { results, active in
            XCTAssertEqual(results.first?.document?.fileURL?.path, grant.appendingPathComponent("Plan.md").path)
            XCTAssertTrue(active)
        }
        await fulfillment(of: [started], timeout: 5)
        let follow = requests.follow(before) { url in
            XCTAssertEqual(url.path, grant.path)
            return grant
        }
        try FileManager.default.moveItem(at: before, to: after)
        follow(after)
        await requests.waitUntilIdle()
    }

    func testSlowReadLeavesTheMainThreadAvailableAndCannotOverrideANewerOpen() async {
        let slowURL = URL(fileURLWithPath: "/tmp/Slow.md")
        let fastURL = URL(fileURLWithPath: "/tmp/Fast.md")
        let started = expectation(description: "Slow read started")
        let slowFinished = expectation(description: "Slow file completed")
        let fastFinished = expectation(description: "Fast file completed independently")
        let release = DispatchSemaphore(value: 0)
        let requests = DocumentOpenRequests { url, _ in
            XCTAssertFalse(Thread.isMainThread)
            if url == slowURL {
                started.fulfill()
                if !Thread.isMainThread { _ = release.wait(timeout: .now() + 5) }
            }
            return Self.opened(url)
        }

        requests.open([slowURL]) { results, mayActivate in
            XCTAssertFalse(mayActivate)
            XCTAssertEqual(results.compactMap(\.document?.fileURL), [slowURL])
            slowFinished.fulfill()
        }
        await fulfillment(of: [started], timeout: 10)
        requests.open([fastURL]) { results, mayActivate in
            XCTAssertTrue(mayActivate)
            XCTAssertEqual(results.compactMap(\.document?.fileURL), [fastURL])
            fastFinished.fulfill()
        }
        await fulfillment(of: [fastFinished], timeout: 10)
        release.signal()
        await fulfillment(of: [slowFinished], timeout: 10)
        await requests.waitUntilIdle()
    }

    func testBatchPreservesFinderOrderAndReportsIndividualFailures() async {
        let first = URL(fileURLWithPath: "/tmp/First.md")
        let missing = URL(fileURLWithPath: "/tmp/Missing.md")
        let second = URL(fileURLWithPath: "/tmp/Second.md")
        let finished = expectation(description: "Batch completed")
        let requests = DocumentOpenRequests { url, _ in
            if url == missing {
                return DocumentOpenResult(document: nil, alert: .documentError("Missing.md"))
            }
            return Self.opened(url)
        }

        requests.open([first, missing, second]) { results, mayActivate in
            XCTAssertTrue(mayActivate)
            XCTAssertEqual(results.map(\.document?.fileURL), [first, nil, second])
            XCTAssertEqual(results[1].alert, .documentError("Missing.md"))
            finished.fulfill()
        }
        await fulfillment(of: [finished], timeout: 10)
    }

    func testOlderBatchCannotPublishAFileAfterTheNewerRequestFinishes() async {
        await checkOverlappingBatches(newerFinishesFirst: true)
    }

    func testOlderBatchCannotPublishAFileWhileTheNewerRequestIsStillReading() async {
        await checkOverlappingBatches(newerFinishesFirst: false)
    }

    func testAnEarlierReadThroughASymlinkCannotBringTheStaleTabBack() async throws {
        let directory = try makeMarkdownTextViewTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Plan.md")
        let link = directory.appendingPathComponent("Alias.md")
        try "First draft".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        await checkOverlappingBatches(newerFinishesFirst: true, overlap: file, earlier: link)
        await checkOverlappingBatches(newerFinishesFirst: false, overlap: link, earlier: file)
        await checkOverlappingBatches(newerFinishesFirst: true, overlap: link, earlier: file) {
            try FileManager.default.removeItem(at: link)
        }
    }

    func testNewerBookmarkPointsToTheFileInAnEarlierBatch() async {
        let current = URL(fileURLWithPath: "/tmp/Current.md")
        let bookmarked = URL(fileURLWithPath: "/tmp/Prior.md")
        await checkOverlappingBatches(
            newerFinishesFirst: true, overlap: bookmarked, earlier: current, openedAt: current
        )
    }

    func testCancellingAPickerAfterAMoveLeavesTheOtherReadAlone() async throws {
        let before = URL(fileURLWithPath: "/tmp/Before.md")
        let moved = URL(fileURLWithPath: "/tmp/After.md")
        let kept = URL(fileURLWithPath: "/tmp/Keep.md")
        let first = expectation(description: "First location read")
        let movedRead = expectation(description: "Second location read")
        let returned = expectation(description: "Both reads finished")
        returned.expectedFulfillmentCount = 2
        let release = DispatchSemaphore(value: 0)
        defer { release.signal(); release.signal() }
        let requests = DocumentOpenRequests { url, _ in
            if url != kept {
                if url == before { first.fulfill() } else { movedRead.fulfill() }
                _ = release.wait(timeout: .now() + 10)
                returned.fulfill()
            }
            return Self.opened(url)
        }

        let cancel = try XCTUnwrap(requests.open([before]) { _, _ in
            XCTFail("A dismissed picker reopened the old selection")
        })
        await fulfillment(of: [first], timeout: 5)
        requests.follow(before, resolvingFolder: { $0 })(moved)
        await fulfillment(of: [movedRead], timeout: 5)
        var opened: [URL] = []
        requests.open([kept]) { results, active in
            XCTAssertTrue(active)
            opened = results.compactMap(\.document?.fileURL)
        }
        cancel()
        cancel()
        await requests.waitUntilIdle()
        XCTAssertEqual(opened, [kept])
        XCTAssertFalse(requests.hasPendingRequests)
        release.signal()
        release.signal()
        await fulfillment(of: [returned], timeout: 5)
    }

    func testCancellingThePickerDoesNotDropAFileFromAnOlderFinderBatch() async throws {
        let first = URL(fileURLWithPath: "/tmp/First.md")
        let slow = URL(fileURLWithPath: "/tmp/Slow.md")
        let readingSecond = expectation(description: "First file is waiting for the second file")
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let requests = DocumentOpenRequests { url, _ in
            if url == slow {
                readingSecond.fulfill()
                _ = release.wait(timeout: .now() + 10)
            }
            return Self.opened(url)
        }
        var opened: [URL] = []
        requests.open([first, slow]) { results, _ in
            opened = results.compactMap(\.document?.fileURL)
        }
        await fulfillment(of: [readingSecond], timeout: 5)
        let cancel = try XCTUnwrap(requests.open([first]) { _, _ in
            XCTFail("Unexpected response from the dismissed picker")
        })
        cancel()
        release.signal()
        await requests.waitUntilIdle()
        XCTAssertEqual(opened, [first, slow])
    }

    func testClosingTheWindowDiscardsOutstandingOpenResults() async {
        let started = expectation(description: "Read started")
        let released = expectation(description: "Read returned")
        let delivered = expectation(description: "Closed window did not receive the result")
        delivered.isInverted = true
        let release = DispatchSemaphore(value: 0)
        let requests = DocumentOpenRequests { url, _ in
            started.fulfill()
            _ = release.wait(timeout: .now() + 5)
            released.fulfill()
            return Self.opened(url)
        }
        requests.open([URL(fileURLWithPath: "/tmp/Closed.md")]) { _, _ in delivered.fulfill() }
        await fulfillment(of: [started], timeout: 10)
        requests.cancelPendingRequests()
        await requests.waitUntilIdle()
        XCTAssertFalse(requests.hasPendingRequests)
        release.signal()
        await fulfillment(of: [released], timeout: 10)
        await fulfillment(of: [delivered], timeout: 0.1)
    }

    private func checkOverlappingBatches(
        newerFinishesFirst: Bool, overlap: URL = URL(fileURLWithPath: "/tmp/Overlap.md"), earlier: URL? = nil,
        openedAt: URL? = nil, afterNewer: () throws -> Void = {}
    ) async {
        let slow = URL(fileURLWithPath: "/tmp/Slow.md")
        let olderWaiting = expectation(description: "Older batch already read the shared file")
        let newerWaiting = expectation(description: "Newer batch started reading the shared file")
        let olderFinished = expectation(description: "Older batch finished")
        let newerFinished = expectation(description: "Newer batch finished")
        let releaseOlder = DispatchSemaphore(value: 0)
        let releaseNewer = DispatchSemaphore(value: 0)
        let reads = OSAllocatedUnfairLock(initialState: 0)
        let requests = DocumentOpenRequests { url, _ in
            if url == slow {
                olderWaiting.fulfill()
                _ = releaseOlder.wait(timeout: .now() + 5)
            } else {
                let isSecond = reads.withLock { attempts in
                    attempts += 1
                    return attempts == 2
                }
                if isSecond {
                    newerWaiting.fulfill()
                    _ = releaseNewer.wait(timeout: .now() + 5)
                    var result = Self.opened(openedAt ?? url)
                    result.recentLocation = .init(
                        accessURL: url, normalizedPath: url.resolvingSymlinksInPath().standardizedFileURL.path
                    )
                    return result
                }
            }
            return Self.opened(url)
        }
        requests.open([earlier ?? overlap, slow]) { results, _ in
            XCTAssertEqual(results.compactMap(\.document?.fileURL), [slow])
            olderFinished.fulfill()
        }
        await fulfillment(of: [olderWaiting], timeout: 10)
        requests.open([overlap]) { results, _ in
            XCTAssertEqual(results.compactMap(\.document?.fileURL), [openedAt ?? overlap])
            newerFinished.fulfill()
        }
        await fulfillment(of: [newerWaiting], timeout: 10)
        if newerFinishesFirst {
            releaseNewer.signal()
            await fulfillment(of: [newerFinished], timeout: 10)
            XCTAssertNoThrow(try afterNewer())
            releaseOlder.signal()
            await fulfillment(of: [olderFinished], timeout: 10)
        } else {
            releaseOlder.signal()
            await fulfillment(of: [olderFinished], timeout: 10)
            releaseNewer.signal()
            await fulfillment(of: [newerFinished], timeout: 10)
        }
    }

    nonisolated private static func opened(_ url: URL) -> DocumentOpenResult {
        DocumentOpenResult(document: MarkdownDocument(
            displayName: url.lastPathComponent, text: "body", fileURL: url,
            savedText: "body", loadedFileModificationDate: nil
        ), alert: nil)
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Covers the off-main external-change probe used by the scene-active scan.
/// The probe reproduces `MarkdownFileService`'s byte-read + decode + compare
/// verbatim; these tests pin that the relocation off the main actor preserves
/// the exact detection semantics (including the mtime-preserving-change
/// guarantee) and that the check is genuinely executable off the main actor.
/// Reads the current thread in a synchronous context so it can be sampled from
/// inside a detached task (`Thread.isMainThread` is unavailable from an async
/// context directly). Global and synchronous, so it is `Sendable`-callable.
private func executingOnMainThread() -> Bool {
    Thread.isMainThread
}

final class ExternalChangeProbeTests: XCTestCase {
    func testProbeReportsUnchangedForUntouchedFile() throws {
        let url = try writeFile("# Original\n", named: "Untouched.md")
        let target = try loadedTarget(at: url)

        XCTAssertEqual(ExternalChangeProbe.run(target), .unchanged)
    }

    func testProbeReportsChangeWithWarningWhenContentDiffers() throws {
        let url = try writeFile("# Original\n", named: "Changed.md")
        let target = try loadedTarget(at: url)

        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)

        guard case .changed(let warning) = ExternalChangeProbe.run(target) else {
            return XCTFail("Expected a content change to be detected")
        }
        let unwrapped = try XCTUnwrap(warning)
        XCTAssertEqual(unwrapped.url, url)
        XCTAssertTrue(unwrapped.fingerprint.exists)
    }

    /// The defended guarantee mirrored from
    /// `MarkdownFileServiceTests.testSaveFailsWhenFileContentChangedButModificationDateDidNotIncrease`:
    /// a tool that rewrites the file's content while preserving its modification
    /// date must still be caught, because the check compares the decoded bytes,
    /// not the timestamp. Relocating the check off the main actor must not
    /// weaken this.
    func testProbeDetectsContentChangeWhenModificationDateForcedBack() throws {
        let url = try writeFile("# Original\n", named: "TimestampConflict.md")
        let service = MarkdownFileService()
        let document = try service.load(url)
        let loadedModificationDate = try XCTUnwrap(document.loadedFileModificationDate)
        let target = ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: document
        )

        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: loadedModificationDate], ofItemAtPath: url.path)

        guard case .changed = ExternalChangeProbe.run(target) else {
            return XCTFail("A mtime-preserving content change must still be detected")
        }
    }

    func testProbeReportsDeletionAsChangeWithMissingFingerprint() throws {
        let url = try writeFile("# Original\n", named: "Deleted.md")
        let target = try loadedTarget(at: url)

        try FileManager.default.removeItem(at: url)

        XCTAssertEqual(
            ExternalChangeProbe.run(target),
            .changed(ExternalChangeWarning(url: url, fingerprint: .missing))
        )
    }

    /// The warning names the document's own URL even though the read holds scope
    /// on the (possibly bookmark-resolved) `documentToCheck.fileURL`, matching
    /// `DocumentAccessService.externalChangeWarning`.
    func testProbeReportsWarningWithOriginalURLWhileReadingResolvedURL() throws {
        let resolvedURL = try writeFile("# Original\n", named: "Resolved.md")
        let originalURL = resolvedURL.deletingLastPathComponent().appendingPathComponent("Requested.md")
        let document = try MarkdownFileService().load(resolvedURL)
        let target = ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: originalURL,
            documentToCheck: document
        )

        try "# Changed elsewhere\n".write(to: resolvedURL, atomically: true, encoding: .utf8)

        guard case .changed(let warning) = ExternalChangeProbe.run(target) else {
            return XCTFail("Expected a content change to be detected")
        }
        XCTAssertEqual(try XCTUnwrap(warning).url, originalURL)
    }

    /// Structural proof that the check runs off the main actor: `run` is
    /// `nonisolated` and captures no non-`Sendable` state, so it executes inside
    /// a detached task on the cooperative pool (never the main thread). The
    /// scene-active scan awaits exactly such a detached task, so the main actor
    /// is suspended — not blocked — for the duration of the disk reads.
    func testProbeRunsOffTheMainActor() async throws {
        let url = try writeFile("# Original\n", named: "OffMain.md")
        let target = try loadedTarget(at: url)

        let (outcome, ranOffMainThread) = await Task.detached(priority: .userInitiated) {
            (ExternalChangeProbe.run(target), !executingOnMainThread())
        }.value

        XCTAssertTrue(ranOffMainThread, "the probe must execute off the main thread")
        XCTAssertEqual(outcome, .unchanged)
    }

    private func loadedTarget(at url: URL) throws -> ResolvedExternalChangeTarget {
        let document = try MarkdownFileService().load(url)
        return ResolvedExternalChangeTarget(
            sessionID: document.sessionID,
            originalURL: url,
            documentToCheck: document
        )
    }

    private func writeFile(_ contents: String, named name: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent(name)
        try contents.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}

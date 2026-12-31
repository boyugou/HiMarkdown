import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownFileServiceTests: XCTestCase {
    func testSavingKeepsTheTagsOfTheFileAndDropsAWrongEncodingName() throws {
        for (name, isRight) in [("UTF-8;134217984", true), ("windows-1252;1280", false)] {
            let url = try makeTemporaryDirectory().appendingPathComponent("Note.md")
            try Data("Old".utf8).write(to: url)
            try (url as NSURL).setResourceValue(["Important"], forKey: .tagNamesKey)
            XCTAssertEqual(setxattr(url.path, "com.apple.TextEncoding", name, name.utf8.count, 0, 0), 0)
            let service = MarkdownFileService()
            var document = try service.load(url)
            document.text = "New"
            try service.save(&document, to: url)

            let saved = URL(fileURLWithPath: url.path)
            XCTAssertEqual(try saved.resourceValues(forKeys: [.tagNamesKey]).tagNames, ["Important"])
            XCTAssertEqual(getxattr(url.path, "com.apple.TextEncoding", nil, 0, 0, 0) > 0, isRight, name)
            XCTAssertFalse(try service.hasExternalChanges(for: document))
        }
    }

    func testLoadsMarkdownFileWithoutChangingText() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Note.md")
        let source = "# Title\n\nA **plain** Markdown file.\n"
        try source.write(to: url, atomically: true, encoding: .utf8)
        let recorder = FileAccessRecorder()

        let document = try MarkdownFileService(fileAccess: recorder.access).load(url)

        XCTAssertEqual(document.displayName, "Note.md")
        XCTAssertEqual(document.fileURL, url)
        XCTAssertEqual(document.text, source)
        XCTAssertEqual(document.lineEnding, .lf)
        XCTAssertEqual(document.textEncoding, .utf8)
        XCTAssertNotNil(document.loadedFileModificationDate)
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(recorder.accessedURLs, [url])
    }

    func testAReplacedFileCannotBlockTheCoordinatorBeforeTheAccessorRuns() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("Notes.md")
        let shortcut = directory.appendingPathComponent("Link.md")
        try Data("Notes".utf8).write(to: file)
        try FileManager.default.createSymbolicLink(at: shortcut, withDestinationURL: file)
        let document = try MarkdownFileService().load(file)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(mkfifo(file.path, 0o600), 0)
        let access = SecurityScopedFileAccess(
            coordinateReading: { _, _ in XCTFail("Coordinating a pipe can wait for a writer") },
            coordinateWriting: { _, _ in XCTFail("A pipe is not a save destination") }
        )
        let service = MarkdownFileService(fileAccess: access)
        XCTAssertThrowsError(try service.load(file))
        XCTAssertThrowsError(try service.load(shortcut))
        XCTAssertThrowsError(try service.hasExternalChanges(for: document))
        var draft = document
        draft.text = "Edited notes"
        XCTAssertThrowsError(try service.save(&draft, to: file))
        XCTAssertEqual(draft.text, "Edited notes")
    }

    func testLoadCoordinatesReadAccess() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Coordinated.md")
        try "# Coordinated read\n".write(to: url, atomically: true, encoding: .utf8)
        var events: [String] = []
        let service = MarkdownFileService(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { _ in
                    events.append("start")
                    return true
                },
                stopAccessing: { _ in
                    events.append("stop")
                },
                coordinateReading: { coordinatedURL, operation in
                    events.append("read \(coordinatedURL.lastPathComponent)")
                    try operation(coordinatedURL)
                },
                coordinateWriting: { _, _ in
                    XCTFail("Loading should not coordinate a write.")
                }
            )
        )

        let document = try service.load(url)

        XCTAssertEqual(document.text, "# Coordinated read\n")
        XCTAssertEqual(events, ["start", "read Coordinated.md", "stop"])
    }

    func testLoadsCRLFMarkdownFileAndRecordsLineEnding() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Windows.md")
        let source = "# Title\r\n\r\nA paragraph.\r\n"
        try source.write(to: url, atomically: true, encoding: .utf8)

        let document = try MarkdownFileService().load(url)

        XCTAssertEqual(document.text, source)
        XCTAssertEqual(document.lineEnding, .crlf)
    }

    func testLoadsUTF8BOMMarkdownFileAndDoesNotExposeBOMInText() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("BOM.md")
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data("# Title\n".utf8))
        try data.write(to: url)

        let document = try MarkdownFileService().load(url)

        XCTAssertEqual(document.text, "# Title\n")
        XCTAssertEqual(document.savedText, "# Title\n")
        XCTAssertEqual(document.textEncoding, .utf8BOM)
    }

    func testLoadFailsWithExplicitUnsupportedEncodingErrorForUndecodableData() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Bad.md")
        // Invalid UTF-8 with no recognized BOM.
        try Data([0x80, 0x81, 0xFE]).write(to: url)

        XCTAssertThrowsError(try MarkdownFileService().load(url)) { error in
            XCTAssertEqual(error as? TextEncoding.DecodeError, .unsupportedEncoding)
        }
    }

    func testLoadsUTF16LEFileAndPreservesEncoding() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("UTF16.md")
        try TextEncoding.utf16LE.encodedData(for: "# 标题\n").write(to: url)

        let document = try MarkdownFileService().load(url)
        XCTAssertEqual(document.text, "# 标题\n")
        XCTAssertEqual(document.textEncoding, .utf16LE)
    }

    func testSavesMarkdownFileWithoutChangingText() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Saved.md")
        let source = "# Saved\n\n`code`\n"
        var document = MarkdownDocument(
            displayName: "Saved.md",
            text: source,
            fileURL: url,
            savedText: "",
            loadedFileModificationDate: nil
        )
        let recorder = FileAccessRecorder()

        try MarkdownFileService(fileAccess: recorder.access).save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), source)
        XCTAssertEqual(document.fileURL, url)
        XCTAssertEqual(document.savedText, source)
        XCTAssertEqual(document.lineEnding, .lf)
        XCTAssertEqual(document.textEncoding, .utf8)
        XCTAssertNotNil(document.loadedFileModificationDate)
        XCTAssertFalse(document.isDirty)
        XCTAssertEqual(recorder.accessedURLs, [url])
    }

    func testSaveCoordinatesWriteAccess() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Coordinated.md")
        var events: [String] = []
        var document = MarkdownDocument(
            displayName: "Coordinated.md",
            text: "# Coordinated write\n",
            fileURL: nil,
            savedText: "",
            loadedFileModificationDate: nil
        )
        let service = MarkdownFileService(
            fileAccess: SecurityScopedFileAccess(
                startAccessing: { _ in
                    events.append("start")
                    return true
                },
                stopAccessing: { _ in
                    events.append("stop")
                },
                coordinateReading: { _, _ in
                    XCTFail("Saving should not coordinate a read.")
                },
                coordinateWriting: { coordinatedURL, operation in
                    events.append("write \(coordinatedURL.lastPathComponent)")
                    try operation(coordinatedURL)
                }
            )
        )

        try service.save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Coordinated write\n")
        XCTAssertEqual(events, ["start", "write Coordinated.md", "stop"])
    }

    func testSavePreservesPreviouslyDetectedCRLFLineEndings() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Windows.md")
        var document = MarkdownDocument(
            displayName: "Windows.md",
            text: "# Edited\n\nNew paragraph\n",
            fileURL: url,
            savedText: "# Original\r\n",
            loadedFileModificationDate: nil,
            lineEnding: .crlf
        )

        try MarkdownFileService().save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Edited\r\n\r\nNew paragraph\r\n")
        XCTAssertEqual(document.text, "# Edited\n\nNew paragraph\n")
        XCTAssertEqual(document.savedText, document.text)
        XCTAssertEqual(document.lineEnding, .crlf)
        XCTAssertFalse(document.isDirty)
    }

    func testSavedCRLFDocumentDoesNotReportExternalChangesImmediatelyAfterSave() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Windows.md")
        var document = MarkdownDocument(
            displayName: "Windows.md",
            text: "# Edited\n\nNew paragraph\n",
            fileURL: url,
            savedText: "# Original\r\n",
            loadedFileModificationDate: nil,
            lineEnding: .crlf
        )
        let service = MarkdownFileService()

        try service.save(&document, to: url)

        XCTAssertFalse(try service.hasExternalChanges(for: document))
    }

    func testSavedLFDocumentContainingCRLFDoesNotReportExternalChangesAfterSave() throws {
        // An LF document can accumulate a stray CRLF in memory (e.g. a paste that
        // preserved CR). Save normalizes the written bytes to LF, but the
        // un-normalized in-memory savedText still holds the CR. The external-change
        // check must compare content independent of line-ending style so this does
        // not read as a phantom "changed on disk" modification.
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Notes.md")
        let textWithStrayCRLF = "# Edited\r\nWith a CRLF line\n"
        var document = MarkdownDocument(
            displayName: "Notes.md",
            text: textWithStrayCRLF,
            fileURL: url,
            savedText: textWithStrayCRLF,
            loadedFileModificationDate: nil,
            lineEnding: .lf
        )
        let service = MarkdownFileService()

        try service.save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Edited\nWith a CRLF line\n")
        XCTAssertEqual(document.lineEnding, .lf)
        XCTAssertFalse(try service.hasExternalChanges(for: document))
    }

    func testSavePreservesUTF8BOMEncoding() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("BOM.md")
        var document = MarkdownDocument(
            displayName: "BOM.md",
            text: "# Edited\n",
            fileURL: url,
            savedText: "",
            loadedFileModificationDate: nil,
            lineEnding: .lf,
            textEncoding: .utf8BOM
        )

        try MarkdownFileService().save(&document, to: url)

        let data = try Data(contentsOf: url)
        XCTAssertEqual(Array(data.prefix(3)), [0xEF, 0xBB, 0xBF])
        XCTAssertEqual(String(data: data.dropFirst(3), encoding: .utf8), "# Edited\n")
        XCTAssertEqual(document.textEncoding, .utf8BOM)
    }

    func testSaveAsToNewURLDoesNotTreatMissingDestinationAsExternalDeletion() throws {
        let directory = try makeTemporaryDirectory()
        let originalURL = directory.appendingPathComponent("Original.md")
        let destinationURL = directory.appendingPathComponent("Copy.md")
        try "# Original\n".write(to: originalURL, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        var document = try service.load(originalURL)
        document.text = "# Copy\n"

        try service.save(&document, to: destinationURL)

        XCTAssertEqual(try String(contentsOf: destinationURL, encoding: .utf8), "# Copy\n")
        XCTAssertEqual(document.fileURL, destinationURL)
        XCTAssertEqual(document.displayName, "Copy.md")
        XCTAssertFalse(document.isDirty)
    }

    func testSaveAsToExistingDifferentURLOverwritesDestinationAfterPanelSelection() throws {
        let directory = try makeTemporaryDirectory()
        let originalURL = directory.appendingPathComponent("Original.md")
        let destinationURL = directory.appendingPathComponent("Existing.md")
        try "# Original\n".write(to: originalURL, atomically: true, encoding: .utf8)
        try "# Existing destination\n".write(to: destinationURL, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        var document = try service.load(originalURL)
        document.text = "# Replacement\n"

        try service.save(&document, to: destinationURL)

        XCTAssertEqual(try String(contentsOf: destinationURL, encoding: .utf8), "# Replacement\n")
        XCTAssertEqual(try String(contentsOf: originalURL, encoding: .utf8), "# Original\n")
        XCTAssertEqual(document.fileURL, destinationURL)
        XCTAssertEqual(document.displayName, "Existing.md")
        XCTAssertFalse(document.isDirty)
    }

    func testDetectsExternalFileChangesAfterLoad() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Conflict.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        let document = try service.load(url)

        Thread.sleep(forTimeInterval: 1.1)
        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)

        XCTAssertTrue(try service.hasExternalChanges(for: document))
    }

    func testExternalFileFingerprintIncludesExistenceModificationDateAndSize() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Fingerprint.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        let document = try service.load(url)

        let fingerprint = try XCTUnwrap(service.externalFileFingerprint(for: document))

        XCTAssertTrue(fingerprint.exists)
        XCTAssertNotNil(fingerprint.modificationDate)
        XCTAssertEqual(fingerprint.fileSize, UInt64(Data("# Original\n".utf8).count))
    }

    func testExternalFileFingerprintReportsMissingLoadedFile() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("MissingFingerprint.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)
        let service = MarkdownFileService()
        let document = try service.load(url)
        try FileManager.default.removeItem(at: url)

        let fingerprint = try XCTUnwrap(service.externalFileFingerprint(for: document))

        XCTAssertEqual(fingerprint, .missing)
    }

    func testSaveFailsWhenFileChangedExternally() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Conflict.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        document.text = "# Local edit\n"

        Thread.sleep(forTimeInterval: 1.1)
        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
    }

    func testUnicodeRepresentationEditIsDirtyAndSavesLiteralBytes() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Accents.md")
        let original = "a\u{301}\u{323}\r\n"
        let edited = "a\u{323}\u{301}\r\n"
        try Data(original.utf8).write(to: url)
        let service = MarkdownFileService()
        var document = try service.load(url)
        let saved = document
        document.text = edited
        XCTAssertTrue(document.isDirty)
        XCTAssertNotEqual(document, saved)
        XCTAssertFalse(DocumentAutoSaveController(saveDocument: { _, _ in }).shouldApply(saved, to: document))
        try service.save(&document, to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data(edited.utf8))
        XCTAssertFalse(document.isDirty)
    }

    func testSaveDetectsAnExternalUnicodeRepresentationChange() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Accents.md")
        try Data("Café\n".utf8).write(to: url)
        let service = MarkdownFileService()
        var document = try service.load(url)
        let external = Data("Cafe\u{301}\n".utf8)
        try external.write(to: url)
        document.text += "Local edit\n"
        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
        XCTAssertEqual(try Data(contentsOf: url), external)
    }

    func testUndecodableExternalReplacementIsAConflictAndRemainsUntouched() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Changed.md")
        try Data("# Original\n".utf8).write(to: url)
        let service = MarkdownFileService()
        var document = try service.load(url)
        document.text = "# Draft\n"
        let externalBytes = Data([0x80, 0x81, 0xFE])
        try externalBytes.write(to: url)

        guard case .changed(let fingerprint, let reload) = try service.observeExternalDisk(for: document) else {
            return XCTFail("Undecodable disk replacement must remain an external change.")
        }
        XCTAssertTrue(fingerprint.exists)
        XCTAssertNil(reload)
        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
        XCTAssertEqual(try Data(contentsOf: url), externalBytes)
        XCTAssertEqual(document.text, "# Draft\n")
        XCTAssertTrue(document.isDirty)
    }

    func testSaveFailsWhenLoadedFileWasDeletedExternally() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Deleted.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        document.text = "# Local edit\n"
        try FileManager.default.removeItem(at: url)

        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalDeletionDetected)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))

        // In the panel of Save As, somebody has chosen this place.
        try service.saveAs(&document, to: url, syntaxOptions: .default)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Local edit\n")
        XCTAssertFalse(document.isDirty)
    }

    func testSaveFailsWhenFileContentChangedButModificationDateDidNotIncrease() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("TimestampConflict.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        let loadedModificationDate = try XCTUnwrap(document.loadedFileModificationDate)
        document.text = "# Local edit\n"

        try "# Changed elsewhere\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: loadedModificationDate], ofItemAtPath: url.path)

        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
    }

    func testSaveFailsWhenFileEncodingChangedExternallyWithoutTextChange() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("EncodingConflict.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        document.text = "# Local edit\n"

        try TextEncoding.utf8BOM.encodedData(for: "# Original\n").write(to: url)

        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
    }

    func testAChangeToOneLineEndingProtectsTheDiskCopyDuringSaveAndAutosave() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Notes.md")
        let service = MarkdownFileService()
        let autosave = DocumentAutoSaveController(saveDocument: service.save)
        for (before, after) in [
            ("甲\n乙\n", "甲\r\n乙\n"),
            ("甲\r\n乙\n", "甲\n乙\r\n"),
            ("甲\n乙\r", "甲\r乙\r")
        ] {
            try Data(before.utf8).write(to: url)
            var document = try service.load(url)
            document.text += "Local"
            try Data(after.utf8).write(to: url)
            XCTAssertTrue(try service.hasExternalChanges(for: document))
            guard case .changed(_, let reload) = try service.observeExternalDisk(for: document) else {
                return XCTFail("A change of line endings needs a reload candidate.")
            }
            XCTAssertEqual(try XCTUnwrap(reload).text, after)
            let result = autosave.autoSave(document)
            XCTAssertNil(result.document)
            XCTAssertNotNil(result.externalChange)
            XCTAssertThrowsError(try service.save(&document, to: url)) { error in
                XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
            }
            XCTAssertEqual(try Data(contentsOf: url), Data(after.utf8))
            XCTAssertEqual(document.savedText, before)
            XCTAssertEqual(document.text, before + "Local")
        }
    }

    func testDetectsExternalLineEndingsThatMatchTheUnnormalizedEditorBuffer() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Notes.md")
        let service = MarkdownFileService()
        try Data("One\r\n".utf8).write(to: url)
        var document = try service.load(url)
        document.text += "Two\n"
        try service.save(&document, to: url)
        XCTAssertEqual(try Data(contentsOf: url), Data("One\r\nTwo\r\n".utf8))
        XCTAssertFalse(try service.hasExternalChanges(for: document))
        try Data(document.text.utf8).write(to: url)
        XCTAssertTrue(try service.hasExternalChanges(for: document))
    }

    func testSaveFailsWhenCRLFFileChangedToLFExternallyWithoutTextChange() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("LineEndingConflict.md")
        try "# Original\r\nSecond line\r\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        document.text = "# Local edit\n"

        try "# Original\nSecond line\n".write(to: url, atomically: true, encoding: .utf8)

        XCTAssertThrowsError(try service.save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
    }

    func testSaveAllowsUnchangedFileWhenModificationDateDidNotIncrease() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("UnchangedTimestamp.md")
        try "# Original\n".write(to: url, atomically: true, encoding: .utf8)

        let service = MarkdownFileService()
        var document = try service.load(url)
        let loadedModificationDate = try XCTUnwrap(document.loadedFileModificationDate)
        document.text = "# Local edit\n"
        try FileManager.default.setAttributes([.modificationDate: loadedModificationDate], ofItemAtPath: url.path)

        try service.save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Local edit\n")
        XCTAssertFalse(document.isDirty)
    }

    func testSaveAfterManualLegacyEncodingReopenConvertsToUTF8WithoutConflict() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Legacy.md")
        // 0x92 is a curly apostrophe in Windows-1252 and is not valid UTF-8.
        let legacyData = Data([0x49, 0x74, 0x92, 0x73, 0x0A])
        try legacyData.write(to: url)
        let decodedText = try XCTUnwrap(ManualTextEncoding.windowsLatin1.decode(legacyData))
        let loadedDate = try XCTUnwrap(
            FileManager.default
                .attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        )
        var document = MarkdownDocument(
            displayName: "Legacy.md",
            text: "It\u{FFFD}s\n",
            fileURL: url,
            savedText: "It\u{FFFD}s\n",
            loadedFileModificationDate: loadedDate,
            lineEnding: .lf,
            textEncoding: .utf8
        )

        document = try XCTUnwrap(document.reopened(
            from: legacyData, as: .windowsLatin1, fileModificationDate: loadedDate, identity: nil
        ))
        XCTAssertEqual(document.text, decodedText)
        document.text += "Converted\n"
        try MarkdownFileService().save(&document, to: url)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "It\u{2019}s\nConverted\n")
        XCTAssertEqual(document.textEncoding, .utf8)
        XCTAssertFalse(document.isDirty)
        XCTAssertNil(document.manualEncodingBaseline)
        XCTAssertFalse(try MarkdownFileService().hasExternalChanges(for: document))
    }

    func testManualReopenChecksOriginalBytesEvenIfTheFileKeepsItsDate() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Draft.md")
        let service = MarkdownFileService()
        let bytes = Data("Café".utf8)
        let date = Date(timeIntervalSince1970: 1_734_000_000)
        try bytes.write(to: url)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        let original = try service.load(url)
        let decoded = try XCTUnwrap(ManualTextEncoding.windowsLatin1.decode(bytes))

        for metadata in [date, nil] {
            try bytes.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
            var draft = try XCTUnwrap(original.reopened(
                from: bytes, as: .windowsLatin1, fileModificationDate: metadata, identity: nil
            ))
            draft.text += " Local edit"
            let remote = Data("Notes".utf8)
            XCTAssertEqual(remote.count, bytes.count)
            try remote.write(to: url)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)

            guard case .changed(_, nil) = try service.observeExternalDisk(for: draft) else {
                XCTFail("Reopening with an encoding must not allow a silent reload or miss the edit")
                continue
            }
            XCTAssertTrue(try service.hasExternalChanges(for: draft))
            XCTAssertThrowsError(try service.save(&draft, to: url)) { error in
                XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
            }
            XCTAssertEqual(try Data(contentsOf: url), remote)
            XCTAssertEqual(draft.text, decoded + " Local edit")
            XCTAssertTrue(draft.isDirty)
        }
    }

    func testManualEncodingReopenStillDetectsAGenuineExternalChange() throws {
        let directory = try makeTemporaryDirectory()
        let url = directory.appendingPathComponent("Legacy.md")
        let legacyData = Data([0x49, 0x74, 0x92, 0x73, 0x0A])
        try legacyData.write(to: url)
        let decodedText = try XCTUnwrap(ManualTextEncoding.windowsLatin1.decode(legacyData))
        let loadedDate = try XCTUnwrap(
            FileManager.default
                .attributesOfItem(atPath: url.path)[.modificationDate] as? Date
        )
        var document = MarkdownDocument(
            displayName: "Legacy.md",
            text: decodedText,
            fileURL: url,
            savedText: decodedText,
            loadedFileModificationDate: loadedDate,
            lineEnding: .lf,
            textEncoding: .utf8
        )
        document = try XCTUnwrap(document.reopened(
            from: legacyData, as: .windowsLatin1, fileModificationDate: loadedDate, identity: nil
        ))

        // Another tool rewrites the file (newer modification date).
        try Data([0x4E, 0x65, 0x77, 0x0A]).write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: loadedDate.addingTimeInterval(5)], ofItemAtPath: url.path
        )

        document.text += "edit\n"
        XCTAssertThrowsError(try MarkdownFileService().save(&document, to: url)) { error in
            XCTAssertEqual(error as? MarkdownFileService.FileError, .externalModificationDetected)
        }
    }

    /// The person edits the file behind the link. A new file in the place of the
    /// link would leave that one with the old text.
    func testSavingThroughALinkWritesItsFileAndKeepsTheLink() throws {
        let directory = try makeTemporaryDirectory()
        let file = directory.appendingPathComponent("Plan.md"), link = directory.appendingPathComponent("Link.md")
        try "First".write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "Plan.md")
        let service = MarkdownFileService()
        var document = try service.load(link)
        for text in ["Second", "Third"] {
            document.text = text
            try service.save(&document, to: link)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), text)
            XCTAssertEqual(try FileManager.default.destinationOfSymbolicLink(atPath: link.path), "Plan.md")
        }
        XCTAssertEqual(document.fileURL?.lastPathComponent, "Link.md")
    }

    private func makeTemporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("HiMarkdownTests", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}

private final class FileAccessRecorder {
    private(set) var accessedURLs: [URL] = []

    var access: SecurityScopedFileAccess {
        SecurityScopedFileAccess(
            startAccessing: { url in
                self.accessedURLs.append(url)
                return false
            },
            stopAccessing: { _ in }
        )
    }
}

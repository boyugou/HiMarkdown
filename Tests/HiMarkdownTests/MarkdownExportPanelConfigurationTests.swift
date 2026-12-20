import UniformTypeIdentifiers
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownExportPanelConfigurationTests: XCTestCase {
    func testHTMLExportConfigurationUsesProductCopyAndSourceDerivedName() {
        let sourceURL = URL(fileURLWithPath: "/Users/example/Long Notes.markdown")
        let configuration = MarkdownExportPanelConfiguration.html(documentURL: sourceURL)

        XCTAssertEqual(configuration.title, "Export as HTML")
        XCTAssertEqual(configuration.message, "Export this document as a standalone HTML file.")
        XCTAssertEqual(configuration.prompt, "Export")
        XCTAssertEqual(configuration.allowedContentTypes, [.html])
        XCTAssertEqual(configuration.nameFieldStringValue, "Long Notes.html")
        XCTAssertEqual(configuration.directoryURL, sourceURL.deletingLastPathComponent())
        XCTAssertEqual(configuration.documentTitle, "Long Notes")
    }

    func testHTMLWithoutStylesExportConfigurationUsesSpecificProductCopy() {
        let sourceURL = URL(fileURLWithPath: "/Users/example/Long Notes.markdown")
        let configuration = MarkdownExportPanelConfiguration.htmlWithoutStyles(documentURL: sourceURL)

        XCTAssertEqual(configuration.title, "Export as HTML (No Styles)")
        XCTAssertEqual(configuration.message, "Export semantic HTML without the theme stylesheet.")
        XCTAssertEqual(configuration.prompt, "Export")
        XCTAssertEqual(configuration.allowedContentTypes, [.html])
        XCTAssertEqual(configuration.nameFieldStringValue, "Long Notes.html")
        XCTAssertEqual(configuration.directoryURL, sourceURL.deletingLastPathComponent())
        XCTAssertEqual(configuration.documentTitle, "Long Notes")
    }

    func testPDFExportConfigurationUsesProductCopyAndFallbackName() {
        let configuration = MarkdownExportPanelConfiguration.pdf(documentURL: nil)

        XCTAssertEqual(configuration.title, "Export as PDF")
        XCTAssertEqual(configuration.message, "Export this document as a paginated PDF file.")
        XCTAssertEqual(configuration.prompt, "Export")
        XCTAssertEqual(configuration.allowedContentTypes, [.pdf])
        XCTAssertEqual(configuration.nameFieldStringValue, "Untitled.pdf")
        XCTAssertEqual(
            configuration.directoryURL,
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        )
        XCTAssertEqual(configuration.documentTitle, "Untitled")
    }

    func testUnsavedAutomaticExportStartsInDownloads() {
        let suiteName = "MarkdownExportPanelConfigurationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let configuration = MarkdownExportPanelConfiguration.pdf(documentURL: nil, defaults: defaults)

        XCTAssertEqual(
            configuration.directoryURL,
            FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        )
    }

    func testAskEveryTimeExportDoesNotForceAStartingFolder() {
        let suiteName = "MarkdownExportPanelConfigurationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(ExportDefaultFolder.askEveryTime.rawValue, forKey: EditorPreferences.exportDefaultFolderKey)

        let sourceURL = URL(fileURLWithPath: "/Users/example/Long Notes.markdown")
        let configuration = MarkdownExportPanelConfiguration.html(documentURL: sourceURL, defaults: defaults)

        XCTAssertNil(configuration.directoryURL)
    }

    func testDocumentFolderExportUsesSourceFolder() {
        let suiteName = "MarkdownExportPanelConfigurationTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(ExportDefaultFolder.documentFolder.rawValue, forKey: EditorPreferences.exportDefaultFolderKey)

        let sourceURL = URL(fileURLWithPath: "/Users/example/Long Notes.markdown")
        let configuration = MarkdownExportPanelConfiguration.html(documentURL: sourceURL, defaults: defaults)

        XCTAssertEqual(configuration.directoryURL, sourceURL.deletingLastPathComponent())
    }

    func testRTFExportConfigurationUsesRichTextType() {
        let sourceURL = URL(fileURLWithPath: "/Users/example/Draft.md")
        let configuration = MarkdownExportPanelConfiguration.rtf(documentURL: sourceURL)

        XCTAssertEqual(configuration.title, "Export as RTF")
        XCTAssertEqual(configuration.message, "Export this document as a rich text file.")
        XCTAssertEqual(configuration.prompt, "Export")
        XCTAssertEqual(configuration.allowedContentTypes, [.rtf])
        XCTAssertEqual(configuration.nameFieldStringValue, "Draft.rtf")
        XCTAssertEqual(configuration.documentTitle, "Draft")
    }
}

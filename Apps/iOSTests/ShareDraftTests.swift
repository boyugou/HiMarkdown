import XCTest
@testable import HiMarkdowniOS

/// The pure content -> draft classification and the filename sanitizer the share
/// extension relies on (the async `NSItemProvider` loading around them can't be
/// exercised headlessly).
final class ShareDraftTests: XCTestCase {
    // MARK: - Builders

    func testTextDraftLandsVerbatimAndDerivesHeadingBaseName() {
        let draft = ShareDraft.text("# Meeting Notes\n\nBody")
        XCTAssertEqual(draft.kind, .text)
        XCTAssertEqual(draft.payload, Data("# Meeting Notes\n\nBody".utf8))
        XCTAssertNil(draft.payloadFileExtension)
        XCTAssertNil(draft.urlString)
        XCTAssertEqual(draft.suggestedBaseName, "Meeting Notes")
    }

    func testTextDraftWithoutHeadingUsesFirstNonEmptyLine() {
        let draft = ShareDraft.text("\n\n  just a plain paragraph\nmore")
        XCTAssertEqual(draft.suggestedBaseName, "just a plain paragraph")
    }

    func testMarkdownFileDraftUsesFileNameWhenPresent() throws {
        let draft = try XCTUnwrap(ShareDraft.markdownFile(Data("# Inner Heading\n".utf8), fileName: "notes.md"))
        XCTAssertEqual(draft.kind, .markdownFile)
        XCTAssertEqual(draft.payloadFileExtension, "md")
        XCTAssertEqual(draft.suggestedBaseName, "notes")
    }

    func testMarkdownFileDraftFallsBackToHeadingWithoutFileName() throws {
        let draft = try XCTUnwrap(ShareDraft.markdownFile(Data("# Inner Heading\n".utf8), fileName: nil))
        XCTAssertEqual(draft.suggestedBaseName, "Inner Heading")
    }

    func testSharedFilePreviewsDecodedTextAndStagesUntouchedBytes() throws {
        let text = "# 原文\r\n正文"
        let bytes = try Data([0xff, 0xfe]) + XCTUnwrap(text.data(using: .utf16LittleEndian))
        let draft = try XCTUnwrap(ShareDraft.markdownFile(bytes, fileName: "Original.md"))
        XCTAssertEqual(draft.preview, text)
        XCTAssertEqual(draft.payload, bytes)
        XCTAssertNil(ShareDraft.markdownFile(bytes.dropLast(), fileName: nil))
    }

    func testURLDraftUsesTitleWhenPresent() {
        let draft = ShareDraft.url("https://example.com/a", title: "An Article")
        XCTAssertEqual(draft.kind, .url)
        XCTAssertEqual(draft.urlString, "https://example.com/a")
        XCTAssertNil(draft.payload)
        XCTAssertEqual(draft.suggestedBaseName, "An Article")
        XCTAssertEqual(draft.preview, "https://example.com/a")
    }

    func testURLDraftFallsBackToHostAndPath() {
        let draft = ShareDraft.url("https://example.com/article", title: nil)
        XCTAssertEqual(draft.suggestedBaseName, "example.com/article")
    }

    func testImageDraftCarriesDataAndLowercasedExtension() {
        let data = Data([0xFF, 0xD8, 0xFF])
        let draft = ShareDraft.image(data, fileExtension: "JPG", suggestedTitle: "A Photo")
        XCTAssertEqual(draft.kind, .image)
        XCTAssertEqual(draft.payload, data)
        XCTAssertEqual(draft.payloadFileExtension, "jpg")
        XCTAssertEqual(draft.suggestedBaseName, "A Photo")
        XCTAssertEqual(draft.preview, "")
    }

    func testImageDraftDefaultsExtensionAndAllowsEmptyName() {
        let draft = ShareDraft.image(Data([0x00]), fileExtension: "", suggestedTitle: nil)
        XCTAssertEqual(draft.payloadFileExtension, "png")
        XCTAssertEqual(draft.suggestedBaseName, "")
    }

    // MARK: - Filename sanitizer

    func testSanitizeStripsPathSeparators() {
        XCTAssertEqual(ShareDraft.sanitizeFileNameComponent("a/b:c\\d"), "a b c d")
    }

    func testSanitizeTrimsAndDropsLeadingDot() {
        XCTAssertEqual(ShareDraft.sanitizeFileNameComponent("  .hidden name  "), "hidden name")
    }

    func testSanitizeCollapsesWhitespaceAndNewlines() {
        XCTAssertEqual(ShareDraft.sanitizeFileNameComponent("a\n\n  b   c"), "a b c")
    }

    func testSanitizeReturnsEmptyForNothingUsable() {
        XCTAssertEqual(ShareDraft.sanitizeFileNameComponent("  ///  "), "")
    }
}

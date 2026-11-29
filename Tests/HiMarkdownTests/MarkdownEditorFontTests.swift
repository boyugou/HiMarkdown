import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownEditorFontTests: XCTestCase {
    private func renderer(fontFamily: String) -> MarkdownAttributeRenderer {
        MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, fontFamily: fontFamily)
        )
    }

    @MainActor
    func testConfiguredFamilyResolves() {
        let font = renderer(fontFamily: "Helvetica").bodyFont(ofSize: 17)
        XCTAssertEqual(font.familyName, "Helvetica")
        XCTAssertEqual(font.pointSize, 17)
    }

    @MainActor
    func testEmptyFamilyFallsBackToSystem() {
        let font = renderer(fontFamily: "").bodyFont(ofSize: 17)
        XCTAssertEqual(font.familyName, NSFont.systemFont(ofSize: 17).familyName)
    }

    @MainActor
    func testUnresolvableFamilyFallsBackToSystem() {
        let font = renderer(fontFamily: "NoSuchFontFamily12345").bodyFont(ofSize: 17)
        XCTAssertEqual(font.familyName, NSFont.systemFont(ofSize: 17).familyName)
    }

    @MainActor
    func testBoldWeightKeepsConfiguredFamily() {
        let font = renderer(fontFamily: "Helvetica").bodyFont(ofSize: 24, weight: .bold)
        XCTAssertEqual(font.familyName, "Helvetica")
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.boldFontMask))
    }

    @MainActor
    func testItalicTraitKeepsConfiguredFamily() {
        let font = renderer(fontFamily: "Helvetica").bodyFont(ofSize: 17, traits: .italic)
        XCTAssertEqual(font.familyName, "Helvetica")
        XCTAssertTrue(NSFontManager.shared.traits(of: font).contains(.italicFontMask))
    }

    @MainActor
    func testRenderedBodyRunUsesConfiguredFamily() throws {
        let rendered = renderer(fontFamily: "Helvetica").render("Body paragraph text.", width: 600)
        let font = try XCTUnwrap(rendered.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(font.familyName, "Helvetica")
    }

    func testEmptyFamilyStoredAsNilInSettings() {
        XCTAssertNil(EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, fontFamily: "").bodyFontName)
        XCTAssertEqual(
            EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, fontFamily: "Menlo").bodyFontName,
            "Menlo"
        )
    }

    @MainActor
    func testInlineSubSuperscriptRespectThemeBodyFontNotSystemSans() throws {
        // sub/sup (and footnote/image-alt/hashtag) inline arms must use the
        // theme body font, not force the system sans — otherwise these snap to
        // a different face mid-line under a serif theme such as Sepia.
        let r = renderer(fontFamily: "Iowan Old Style")
        let source = "H~2~O and X^3^ end"
        let rendered = r.render(source, width: 600)
        let ns = source as NSString
        let subLoc = ns.range(of: "2").location
        let supLoc = ns.range(of: "3").location
        let subFont = try XCTUnwrap(rendered.attribute(.font, at: subLoc, effectiveRange: nil) as? NSFont)
        let supFont = try XCTUnwrap(rendered.attribute(.font, at: supLoc, effectiveRange: nil) as? NSFont)
        XCTAssertEqual(subFont.familyName, "Iowan Old Style")
        XCTAssertEqual(supFont.familyName, "Iowan Old Style")
    }

    @MainActor
    func testInlineCodeFontTracksBodyFontSize() throws {
        // Inline code was frozen at 15.5pt regardless of body size; it must
        // scale with the body so it doesn't read tiny at large zoom.
        let big = MarkdownAttributeRenderer(
            settings: EditorRenderSettings(bodyFontSize: 28, lineHeightMultiple: 1.18)
        )
        let rendered = big.render("text `code` text", width: 600)
        var codeSize: CGFloat = 0
        rendered.enumerateAttribute(.font, in: NSRange(location: 0, length: rendered.length)) { value, range, _ in
            if let f = value as? NSFont, f.fontDescriptor.symbolicTraits.contains(.monoSpace) {
                codeSize = max(codeSize, f.pointSize)
            }
            _ = range
        }
        XCTAssertGreaterThan(codeSize, 17, "inline code should scale up with a 28pt body, got \(codeSize)")
    }

    private func codeRenderer(codeFontFamily: String) -> MarkdownAttributeRenderer {
        MarkdownAttributeRenderer(
            settings: EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, codeFontFamily: codeFontFamily)
        )
    }

    @MainActor
    func testConfiguredCodeFamilyResolves() {
        let font = codeRenderer(codeFontFamily: "Courier New").codeFont(ofSize: 14)
        XCTAssertEqual(font.familyName, "Courier New")
    }

    @MainActor
    func testEmptyCodeFamilyFallsBackToMonospacedSystem() {
        let font = codeRenderer(codeFontFamily: "").codeFont(ofSize: 14)
        XCTAssertEqual(font.familyName, NSFont.monospacedSystemFont(ofSize: 14, weight: .regular).familyName)
    }

    @MainActor
    func testUnresolvableCodeFamilyFallsBackToMonospacedSystem() {
        let font = codeRenderer(codeFontFamily: "NoSuchMonoFont999").codeFont(ofSize: 14)
        XCTAssertEqual(font.familyName, NSFont.monospacedSystemFont(ofSize: 14, weight: .regular).familyName)
    }

    @MainActor
    func testRenderedInlineCodeUsesConfiguredCodeFamily() throws {
        let rendered = codeRenderer(codeFontFamily: "Courier New").render("text `code` text", width: 600)
        // The code span sits at the backtick-delimited run; find a run whose
        // font is the configured code family.
        var found = false
        rendered.enumerateAttribute(.font, in: NSRange(location: 0, length: rendered.length)) { value, _, _ in
            if (value as? NSFont)?.familyName == "Courier New" { found = true }
        }
        XCTAssertTrue(found, "an inline-code run should use the configured code font family")
    }

    func testEmptyCodeFamilyStoredAsNilInSettings() {
        XCTAssertNil(EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, codeFontFamily: "").codeFontName)
        XCTAssertEqual(
            EditorPreferences.settings(fontSize: 17, lineHeight: 1.18, codeFontFamily: "Menlo").codeFontName,
            "Menlo"
        )
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class EditorRenderSettingsTests: XCTestCase {
    func testDefaultSettingsMatchProductTypographyBaseline() {
        let settings = EditorRenderSettings.default

        XCTAssertEqual(settings.bodyFontSize, 17)
        XCTAssertEqual(settings.lineHeightMultiple, 1.18)
    }

    func testSettingsClampFontSizeToSupportedRange() {
        // The actually-rendered size is clamped to `scaledFontSizeRange`
        // (13...60), wider than the reader's own slider/zoom UI range
        // (`fontSizeRange`, 13...28) — a Dynamic-Type-scaled value on iOS can
        // legitimately land well above 28 and must not be silently clamped
        // back down to the slider's own ceiling.
        XCTAssertEqual(EditorRenderSettings(bodyFontSize: 9, lineHeightMultiple: 1.18).bodyFontSize, 13)
        XCTAssertEqual(EditorRenderSettings(bodyFontSize: 40, lineHeightMultiple: 1.18).bodyFontSize, 40)
        XCTAssertEqual(EditorRenderSettings(bodyFontSize: 90, lineHeightMultiple: 1.18).bodyFontSize, 60)
    }

    func testSettingsClampLineHeightToSupportedRange() {
        XCTAssertEqual(EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 0.7).lineHeightMultiple, 1.0)
        XCTAssertEqual(EditorRenderSettings(bodyFontSize: 17, lineHeightMultiple: 2.0).lineHeightMultiple, 1.6)
    }

    func testCodeLineNumbersDefaultOffAndCanBeEnabled() {
        XCTAssertFalse(EditorRenderSettings.default.showsCodeBlockLineNumbers)

        let settings = EditorRenderSettings(
            bodyFontSize: 17,
            lineHeightMultiple: 1.18,
            showsCodeBlockLineNumbers: true
        )

        XCTAssertTrue(settings.showsCodeBlockLineNumbers)
    }
}

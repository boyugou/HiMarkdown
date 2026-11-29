import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class LargeMarkdownFixtureTests: XCTestCase {
    func testFixtureGeneratorCreatesAtLeastRequestedByteCount() {
        let fixture = LargeMarkdownFixture.make(byteCount: 32_768)

        XCTAssertGreaterThanOrEqual(fixture.utf8.count, 32_768)
        XCTAssertTrue(fixture.contains("# Section"))
        XCTAssertTrue(fixture.contains("```swift"))
        XCTAssertTrue(fixture.contains("![Diagram]"))
    }

    func testFixtureGeneratorIsDeterministic() {
        XCTAssertEqual(
            LargeMarkdownFixture.make(byteCount: 8_192),
            LargeMarkdownFixture.make(byteCount: 8_192)
        )
    }
}

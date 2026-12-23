import XCTest
@testable import HiMarkdown

final class AcknowledgementsTests: XCTestCase {
    func testNamesEveryBundledLibraryWithItsLicense() throws {
        let libraries = Acknowledgements.bundled.libraries
        XCTAssertEqual(libraries.map(\.name), ["MathJax 3.2.2", "Mermaid 10.9.1"])
        XCTAssertEqual(
            libraries.map(\.notice),
            [
                "Copyright © The MathJax Consortium\nLicensed under the Apache License, Version 2.0",
                "Copyright (c) 2014-2022 Knut Sveidqvist\nLicensed under the MIT License",
            ]
        )
        XCTAssertTrue(libraries[0].license.contains("END OF TERMS AND CONDITIONS"))
        XCTAssertTrue(libraries[1].license.hasSuffix("DEALINGS IN THE SOFTWARE."))
    }

    /// Lines broken for a terminal wrap raggedly in a window.
    func testLicensesLeaveLineBreaksToTheWindow() {
        for library in Acknowledgements.bundled.libraries {
            for paragraph in library.license.components(separatedBy: "\n\n") where paragraph.contains("\n") {
                let lines = paragraph.components(separatedBy: "\n")
                XCTAssertTrue(lines.allSatisfy { $0.count < 40 }, "Broken inside a sentence: \(paragraph)")
            }
        }
    }
}

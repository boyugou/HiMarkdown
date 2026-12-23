import XCTest
@testable import HiMarkdown

final class AcknowledgementsTests: XCTestCase {
    func testNamesEveryBundledLibraryWithItsLicense() throws {
        let libraries = Acknowledgements.bundled.libraries
        XCTAssertEqual(libraries.map(\.name), [
            "MathJax 3.2.2", "Mermaid 13.0.0", "d3-sankey 0.12.3", "d3-array 2.12.1", "d3-shape 1.3.7",
            "d3-hierarchy 3.1.2",
            "d3-format 3.1.2", "venn.js 2.0.0", "fmin 0.0.4", "ZenUML Core",
        ])
        XCTAssertEqual(
            libraries.prefix(2).map(\.notice),
            [
                "Copyright © The MathJax Consortium\nLicensed under the Apache License, Version 2.0",
                "Copyright (c) 2014 - 2026 Knut Sveidqvist\nLicensed under the MIT License",
            ]
        )
        XCTAssertTrue(libraries[0].license.contains("END OF TERMS AND CONDITIONS"))
        XCTAssertTrue(libraries[1].license.hasSuffix("DEALINGS IN THE SOFTWARE."))
        for library in libraries {
            XCTAssertTrue(library.notice.hasPrefix("Copyright"), library.name)
            XCTAssertFalse(library.license.isEmpty, library.name)
        }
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

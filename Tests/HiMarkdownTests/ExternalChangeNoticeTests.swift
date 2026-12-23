import SwiftUI
import XCTest
@testable import HiMarkdown

@MainActor
final class ExternalChangeNoticeTests: XCTestCase {
    private func notice(fileExists: Bool, hasUnsavedEdits: Bool) -> ExternalChangeNotice {
        ExternalChangeNotice(fileExists: fileExists, hasUnsavedEdits: hasUnsavedEdits, saveCopy: {}, revert: {})
    }

    func testNamesTheEditsThatAreAtRisk() {
        XCTAssertTrue(notice(fileExists: true, hasUnsavedEdits: true).consequence.contains("Your edits are not saved"))
        XCTAssertFalse(notice(fileExists: true, hasUnsavedEdits: false).consequence.contains("edits"))
    }

    func testDoesNotAskForATallWindow() {
        for (fileExists, hasUnsavedEdits) in [(true, true), (true, false), (false, false)] {
            let host = NSHostingController(rootView: notice(fileExists: fileExists, hasUnsavedEdits: hasUnsavedEdits))
            XCTAssertLessThan(host.sizeThatFits(in: CGSize(width: 1, height: 10000)).height, 220)
        }
    }

    func testSaysThatADeletedFileLeavesTheOnlyCopyInTheWindow() {
        for hasUnsavedEdits in [true, false] {
            let notice = notice(fileExists: false, hasUnsavedEdits: hasUnsavedEdits)
            XCTAssertEqual(notice.title, "This file was deleted or moved")
            XCTAssertTrue(notice.consequence.contains("only in this window"))
        }
    }
}

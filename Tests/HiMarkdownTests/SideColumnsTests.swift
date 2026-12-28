import XCTest
@testable import HiMarkdown

final class SideColumnsTests: XCTestCase {
    private var both = SideColumns(sidebarWidth: 240, outlineWidth: 280, wantsSidebar: true, wantsOutline: true)

    func testTheOutlineGivesWayBeforeTheSidebarAndBothReturn() {
        var seen: [String] = []
        for width in [1100, 940, 939, 660, 659, 480, 659, 660, 939, 940] as [CGFloat] {
            both.windowWidth = width
            seen.append("\(Int(width)): \(both.showsSidebar ? "sidebar" : "-") \(both.showsOutline ? "outline" : "-")")
        }
        XCTAssertEqual(seen, [
            "1100: sidebar outline", "940: sidebar outline", "939: sidebar -", "660: sidebar -", "659: - -",
            "480: - -", "659: - -", "660: sidebar -", "939: sidebar -", "940: sidebar outline"
        ])
    }

    func testThePageKeepsItsWidthForEveryWidthOfTheColumns() {
        for sidebar in stride(from: CGFloat(200), through: 320, by: 40) {
            for outline in stride(from: CGFloat(220), through: 360, by: 20) {
                for width in stride(from: SideColumns.minimumWindowWidth, through: 1400, by: 7) {
                    var columns = SideColumns(
                        windowWidth: width, sidebarWidth: sidebar, outlineWidth: outline,
                        wantsSidebar: true, wantsOutline: true
                    )
                    let page = width - (columns.showsSidebar ? sidebar : 0) - (columns.showsOutline ? outline : 0)
                    XCTAssertGreaterThanOrEqual(page, SideColumns.minimumPageWidth)
                    if columns.showsOutline { XCTAssertTrue(columns.showsSidebar) }
                    columns.wantsSidebar = false
                    XCTAssertEqual(columns.showsOutline, width >= outline + SideColumns.minimumPageWidth)
                }
            }
        }
    }

    func testAClosingColumnDoesNotSeemToFitAgain() {
        both.windowWidth = 600
        for width in [180, 90, 0] as [CGFloat] {
            both.measured(.sidebar, width: width)
            both.measured(.outline, width: width)
            XCTAssertFalse(both.showsSidebar || both.showsOutline, "\(width)")
        }
        both.measured(.sidebar, width: 300)
        both.windowWidth = 719
        XCTAssertFalse(both.showsSidebar)
        both.windowWidth = 720
        XCTAssertTrue(both.showsSidebar)
    }

    func testAColumnAskedForReplacesTheOtherOnlyWhenBothDoNotFit() {
        both.windowWidth = 800
        var outlineAsked = both
        outlineAsked.makeRoom(for: .outline)
        XCTAssertTrue(outlineAsked.showsOutline)
        XCTAssertFalse(outlineAsked.wantsSidebar)

        var sidebarAsked = both
        sidebarAsked.makeRoom(for: .sidebar)
        XCTAssertTrue(sidebarAsked.showsSidebar)
        XCTAssertFalse(sidebarAsked.wantsOutline)

        both.windowWidth = 1000
        both.makeRoom(for: .outline)
        XCTAssertTrue(both.showsSidebar && both.showsOutline)
    }

    func testTheWindowGrowsWithinItsScreen() {
        let screen = CGRect(x: 100, y: 0, width: 1000, height: 800)
        func grow(_ x: CGFloat, _ width: CGFloat, to needed: CGFloat) -> CGRect? {
            SideColumns.frame(CGRect(x: x, y: 50, width: width, height: 500), growingTo: needed, on: screen)
        }
        XCTAssertEqual(grow(150, 700, to: 940), CGRect(x: 150, y: 50, width: 940, height: 500))
        XCTAssertEqual(grow(380, 700, to: 940), CGRect(x: 160, y: 50, width: 940, height: 500))
        XCTAssertEqual(grow(150, 960, to: 940)?.width, 960, "it never shrinks")
        XCTAssertNil(grow(150, 700, to: 1040))
    }
}

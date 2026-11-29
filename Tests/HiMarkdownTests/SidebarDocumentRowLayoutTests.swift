import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class SidebarDocumentRowLayoutTests: XCTestCase {
    func testStatusAndCloseAffordancesReserveStableSlots() {
        XCTAssertGreaterThan(SidebarDocumentRowLayout.dirtyIndicatorSlotWidth, 0)
        XCTAssertGreaterThan(SidebarDocumentRowLayout.closeButtonSlotWidth, 0)
    }

    func testDirtyIndicatorOnlyFadesInsteadOfChangingLayout() {
        XCTAssertEqual(SidebarDocumentRowLayout.dirtyIndicatorOpacity(isDirty: true), 1)
        XCTAssertEqual(SidebarDocumentRowLayout.dirtyIndicatorOpacity(isDirty: false), 0)
    }

    func testCloseButtonOnlyFadesInsteadOfChangingLayout() {
        XCTAssertEqual(SidebarDocumentRowLayout.closeButtonOpacity(isHovering: true), 1)
        XCTAssertEqual(SidebarDocumentRowLayout.closeButtonOpacity(isHovering: false), 0)
    }
}

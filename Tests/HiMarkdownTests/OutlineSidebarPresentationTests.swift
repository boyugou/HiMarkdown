import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class OutlineSidebarPresentationTests: XCTestCase {
    func testOutlinePaneUsesInspectorWidthRange() {
        XCTAssertEqual(OutlineSidebarPresentation.minWidth, 220)
        XCTAssertEqual(OutlineSidebarPresentation.idealWidth, 280)
        XCTAssertEqual(OutlineSidebarPresentation.maxWidth, 360)
        XCTAssertLessThan(OutlineSidebarPresentation.minWidth, OutlineSidebarPresentation.idealWidth)
        XCTAssertLessThan(OutlineSidebarPresentation.idealWidth, OutlineSidebarPresentation.maxWidth)
    }

    func testOutlineRowsAllowBoundedSoftWrapping() {
        XCTAssertEqual(OutlineSidebarPresentation.rowLineLimit, 3)
    }

    func testOutlineChromeUsesSharedSpacingTokens() {
        XCTAssertEqual(OutlineSidebarPresentation.headerHeight, 46)
        XCTAssertEqual(OutlineSidebarPresentation.filterVerticalPadding, 9)
        XCTAssertEqual(OutlineSidebarPresentation.filterFieldHeight, 30)
        XCTAssertEqual(OutlineSidebarPresentation.filterFieldCornerRadius, 7)
        XCTAssertEqual(OutlineSidebarPresentation.rowVerticalPadding, 8)
        XCTAssertEqual(OutlineSidebarPresentation.rowHorizontalPadding, 14)
        XCTAssertEqual(OutlineSidebarPresentation.rowPlateHorizontalInset, 8)
        XCTAssertEqual(OutlineSidebarPresentation.levelIndent, 14)
        XCTAssertEqual(OutlineSidebarPresentation.rowCornerRadius, 6)
    }

    func testOutlineRowsAvoidPerSelectionAnimations() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")

        XCTAssertFalse(
            source
                .contains(
                    "withAnimation(.easeInOut(duration: OutlineSidebarPresentation.activeScrollAnimationDuration))"
                ),
            "active outline row tracking should not animate on every selection change because it competes with editor scrolling and layout on the main thread"
        )
        XCTAssertFalse(
            source
                .contains("withAnimation(.easeInOut(duration: OutlineSidebarPresentation.rowHoverAnimationDuration))"),
            "outline hover feedback should update directly so list scrolling does not enqueue row animations"
        )
    }

    func testOutlineClickDoesNotAutoCenterAlreadyVisibleRow() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")
        let selectStart = try XCTUnwrap(source.range(of: "onSelect: {"))
        let moveStart = try XCTUnwrap(source.range(of: "onMove: { up in"))
        let selectBody = source[selectStart.lowerBound..<moveStart.lowerBound]
        XCTAssertTrue(selectBody.contains("suppressNextActiveScrollID = item.id"))

        let activeChangeStart = try XCTUnwrap(source.range(of: ".onChange(of: active)"))
        let activeChangeBody = source[activeChangeStart.lowerBound...]
        XCTAssertTrue(activeChangeBody.contains("if suppressNextActiveScrollID == newActive"))
        XCTAssertTrue(activeChangeBody.contains("return"))
        XCTAssertTrue(activeChangeBody.contains("proxy.scrollTo(newActive, anchor: .center)"))
    }

    func testOutlineTextChangesAreDebouncedBeforeRescanningHeadings() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")
        let textChangeStart = try XCTUnwrap(source.range(of: ".onChange(of: text)"))
        let filterChangeStart = try XCTUnwrap(source.range(of: ".onChange(of: filterQuery)"))
        let textChangeBody = source[textChangeStart.lowerBound..<filterChangeStart.lowerBound]

        XCTAssertTrue(textChangeBody.contains("scheduleOutlineRefresh(from: newText)"))
        XCTAssertFalse(
            textChangeBody.contains("refreshOutlineItems(from: newText)"),
            "document text changes arrive on every keystroke; outline rescans should be debounced instead of scanning the whole document synchronously"
        )
        XCTAssertTrue(source.contains("@State private var pendingOutlineRefresh: DispatchWorkItem?"))
        XCTAssertTrue(source.contains("DispatchQueue.main.asyncAfter(deadline: .now() + Self.outlineRefreshDelay"))
    }

    func testOutlineContextMenuUsesPrecomputedMoveAvailability() throws {
        let sidebar = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")
        let row = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowView.swift")

        XCTAssertTrue(sidebar.contains("let moveAvailability = moveAvailabilityByID"))
        XCTAssertTrue(sidebar.contains("@State private var moveAvailabilityByID"))
        XCTAssertTrue(sidebar.contains("refreshOutlineDerivedCaches(for: refreshedItems)"))
        XCTAssertTrue(row.contains(".disabled(moveAvailability?.canMoveUp != true)"))
        XCTAssertTrue(row.contains(".disabled(moveAvailability?.canMoveDown != true)"))
        XCTAssertFalse(
            sidebar.contains("private func canMove") || row.contains("private func canMove"),
            "outline row context menus must not compute move edits during SwiftUI layout"
        )
        XCTAssertFalse(
            sidebar.contains("MarkdownOutlineReorder.edit(\n            in: text") || row
                .contains("MarkdownOutlineReorder.edit(\n            in: text"),
            "move availability should be computed once from current outline items, not by reparsing the document for every row"
        )
    }

    func testOutlineIsHostedInANativeInspectorColumn() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/EditorWorkspaceView.swift")

        XCTAssertTrue(
            source.contains(".inspector(isPresented: $showOutline)"),
            "the outline must be a native trailing inspector column so the editor reflows to the reserved width instead of being clipped by an overlaid panel"
        )
        XCTAssertTrue(
            source.contains(".inspectorColumnWidth("),
            "the inspector column should declare its own width range so the system manages the drag-resizable divider"
        )
    }

    func testOutlineRowsConstrainPaddingInsideThePanelWidth() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowView.swift")
            .filter { !$0.isWhitespace }

        let leadingPadding = try XCTUnwrap(
            source
                .range(of: ".padding(.leading,OutlineSidebarPresentation.rowHorizontalPadding")
        )
        let trailingPadding = try XCTUnwrap(
            source
                .range(of: ".padding(.trailing,OutlineSidebarPresentation.rowHorizontalPadding)")
        )
        let rowFrame = try XCTUnwrap(source.range(of: ".frame(maxWidth:.infinity,alignment:.leading)"))

        XCTAssertLessThan(leadingPadding.lowerBound, rowFrame.lowerBound)
        XCTAssertLessThan(trailingPadding.lowerBound, rowFrame.lowerBound)
    }

    func testOutlineRowPlateIsInsetInsideTheClickableRow() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowView.swift")

        let rowFrame = try XCTUnwrap(source.range(of: ".frame(maxWidth: .infinity, alignment: .leading)"))
        let plate = try XCTUnwrap(source.range(of: "rowPlate(isActive: isActive, isHovered: isHovered)"))
        let plateInset = try XCTUnwrap(
            source
                .range(of: ".padding(.horizontal, OutlineSidebarPresentation.rowPlateHorizontalInset)")
        )
        let contentShape = try XCTUnwrap(source.range(of: ".contentShape(Rectangle())"))

        XCTAssertLessThan(rowFrame.lowerBound, plate.lowerBound)
        XCTAssertLessThan(plate.lowerBound, plateInset.lowerBound)
        XCTAssertLessThan(plateInset.lowerBound, contentShape.lowerBound)
    }

    func testOutlineHoverStateIsIsolatedPerRow() throws {
        let sidebar = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")
        let row = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowView.swift")
        let title = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowTitleView.swift")

        XCTAssertFalse(
            sidebar.contains("hoveredItemID"),
            "hover state in the parent outline view invalidates every visible row during mouse movement and scroll"
        )
        XCTAssertTrue(sidebar.contains("OutlineSidebarRowView("))
        XCTAssertTrue(sidebar.contains(".equatable()"))
        XCTAssertTrue(row.contains("struct OutlineSidebarRowView: View, Equatable"))
        XCTAssertTrue(row.contains("@State private var isHovered"))
        XCTAssertTrue(row.contains("OutlineSidebarRowTitleView("))
        XCTAssertTrue(row.contains(".equatable()"))
        XCTAssertFalse(
            row.contains("titleAttributedString()"),
            "hover-only row updates should not rebuild attributed outline titles"
        )
        XCTAssertTrue(title.contains("struct OutlineSidebarRowTitleView: View, Equatable"))
        XCTAssertTrue(title.contains("private func titleAttributedString() -> AttributedString"))
    }

    func testOutlineRowsDoNotEachSubscribeToSectionNumberPreference() throws {
        let sidebar = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")
        let row = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarRowView.swift")

        XCTAssertTrue(sidebar.contains("@AppStorage(EditorPreferences.outlineSectionNumberingKey)"))
        XCTAssertTrue(sidebar.contains("showSectionNumbers: $showSectionNumbers"))
        XCTAssertTrue(row.contains("@Binding var showSectionNumbers: Bool"))
        XCTAssertFalse(
            row.contains("@AppStorage(EditorPreferences.outlineSectionNumberingKey)"),
            "each outline row subscribing to the section-number preference broadens SwiftUI invalidation during outline scrolling and active-row updates"
        )
    }

    func testOutlineListAvoidsPerRowGeometryReaderWidthPlumbing() throws {
        let source = try readSourceFile("Sources/HiMarkdown/Views/OutlineSidebarView.swift")

        XCTAssertFalse(
            source.contains("GeometryReader"),
            "outline rows should fill the native inspector width through flexible frames; a GeometryReader width dependency makes every inspector/window resize invalidate row layout"
        )
        XCTAssertFalse(source.contains("width: geometry.size.width"))
        XCTAssertFalse(source.contains("width: CGFloat"))
    }

    private func readSourceFile(_ relativePath: String) throws -> String {
        var root = URL(fileURLWithPath: #filePath)
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        root.deleteLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relativePath), encoding: .utf8)
    }
}

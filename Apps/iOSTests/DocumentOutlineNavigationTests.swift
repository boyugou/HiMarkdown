import UIKit
import XCTest
@testable import HiMarkdowniOS

@MainActor
final class DocumentOutlineNavigationTests: XCTestCase {
    func testOutlineTitlesUseRenderedInlineTextAndKeepLiteralPunctuation() {
        let controller = MarkdownEditorController()
        controller.source = """
        # #Tag **中文** [Guide](https://example.com/path) `snake_case` 📝 ###

        Read *this* and \\*literally\\*
        ---------------------------

        ######
        """
        let outline = controller.parseCache.outline()
        XCTAssertEqual(outline.entries.map(\.title), ["#Tag 中文 Guide snake_case 📝", "Read this and *literally*", ""])
        XCTAssertEqual(outline.entries.map(\.level), [1, 2, 6])
    }

    func testLongRowsRespondToLiveTextSizeAndExposeHeadingSemantics() async throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIViewController()
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        let panel = DocumentOutlineViewController()
        host.addChild(panel)
        panel.view.frame = CGRect(x: 0, y: 0, width: 272, height: 800)
        host.view.addSubview(panel.view)
        panel.didMove(toParent: host)
        let list = try XCTUnwrap(panel.view.subviews.compactMap { $0 as? UICollectionView }.first)
        let controller = MarkdownEditorController()
        let title = "阅读与编辑 Notes for the next revision of the accessibility guide"
        controller.source = "###### " + title + "\n\n# Other"
        let outline = controller.parseCache.outline()
        panel.traitOverrides.preferredContentSizeCategory = .large
        panel.updateTraitsIfNeeded()
        panel.update(outline: outline, activeLocation: 0)
        await Task.yield()
        list.layoutIfNeeded()
        let path = IndexPath(item: 0, section: 0)
        func row() throws -> (UICollectionViewCell, UIListContentConfiguration) {
            let cell = try XCTUnwrap(list.cellForItem(at: path))
            return (cell, try XCTUnwrap(cell.contentConfiguration as? UIListContentConfiguration))
        }
        let (normalCell, normal) = try row()
        let height = normalCell.bounds.height
        panel.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        panel.updateTraitsIfNeeded()
        panel.view.layoutIfNeeded()
        await Task.yield()
        list.layoutIfNeeded()
        let (largeCell, large) = try row()
        XCTAssertGreaterThan(large.textProperties.font.pointSize, normal.textProperties.font.pointSize * 1.5)
        XCTAssertGreaterThan(largeCell.bounds.height, height)
        let content = try XCTUnwrap(
            largeCell.contentView as? UIListContentView ?? largeCell.contentView.subviews
                .compactMap { $0 as? UIListContentView }.first
        )
        // The label of the row knows best where it breaks its lines. That differs between systems.
        func labels(in view: UIView) -> [UILabel] {
            (view as? UILabel).map { [$0] } ?? view.subviews.flatMap(labels)
        }
        let label = try XCTUnwrap(labels(in: content).first { $0.text == title })
        let needed = label.sizeThatFits(CGSize(width: label.bounds.width, height: .greatestFiniteMagnitude))
        XCTAssertEqual(label.numberOfLines, 0)
        XCTAssertGreaterThan(needed.height, 4 * label.font.lineHeight)
        XCTAssertGreaterThanOrEqual(label.bounds.height + 1, needed.height)
        XCTAssertTrue(largeCell.bounds.contains(label.convert(label.bounds, to: largeCell)))
        XCTAssertLessThan(large.directionalLayoutMargins.leading, normal.directionalLayoutMargins.leading)
        XCTAssertEqual(largeCell.accessibilityLabel, title)
        XCTAssertTrue(largeCell.accessibilityTraits.contains(.header))
        XCTAssertTrue(largeCell.accessibilityTraits.contains(.selected))
        XCTAssertEqual(
            largeCell.accessibilityAttributedLabel?
                .attribute(.accessibilityTextHeadingLevel, at: 0, effectiveRange: nil) as? Int,
            6
        )
        panel.update(outline: outline, activeLocation: outline.entries[1].location)
        XCTAssertFalse(largeCell.accessibilityTraits.contains(.selected))
    }

    func testNarrowingTheWindowRestoresWritingSpaceAndKeepsPendingInput() throws {
        let saved = EditorPreferenceStore.outlineVisible
        defer { EditorPreferenceStore.outlineVisible = saved }
        let host = EditorViewController(document: MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/unused.md")))
        host.loadViewIfNeeded()
        func resize(_ width: CGFloat, to sizeClass: UIUserInterfaceSizeClass) {
            host.view.frame = CGRect(x: 0, y: 0, width: width, height: 660)
            host.traitOverrides.horizontalSizeClass = sizeClass
            host.updateTraitsIfNeeded()
            host.view.layoutIfNeeded()
        }
        resize(900, to: .regular)
        let view = host.controller.textView
        host.controller.source = "# Title\n\nDraft 📝 "
        host.showOutlinePanel(animated: false)
        view.selectedRange = NSRange(location: view.textStorage.length, length: 0)
        view.setMarkedText("zhong", selectedRange: NSRange(location: 5, length: 0))
        let selection = view.selectedRange
        resize(550, to: .regular)
        XCTAssertFalse(
            host.isOutlineInlineShown,
            "The Files sidebar can narrow the editor without changing its size class"
        )
        XCTAssertEqual(view.bounds.width, 550, accuracy: 1)
        resize(390, to: .compact)
        XCTAssertFalse(host.isOutlineInlineShown)
        XCTAssertEqual(view.bounds.width, host.view.safeAreaLayoutGuide.layoutFrame.width, accuracy: 1)
        XCTAssertTrue(EditorPreferenceStore.outlineVisible)
        XCTAssertNotNil(view.markedTextRange)
        // Closing the outline in another document changes the default for new
        // windows. Keep this window's own choice when it widens.
        EditorPreferenceStore.outlineVisible = false
        resize(900, to: .regular)
        XCTAssertTrue(host.isOutlineInlineShown)
        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertNotNil(view.markedTextRange)
        view.insertText("中")
        XCTAssertEqual(host.controller.source, "# Title\n\nDraft 📝 中")
        host.hideOutlinePanel(animated: false)
        resize(390, to: .compact)
        resize(900, to: .regular)
        XCTAssertFalse(host.isOutlineInlineShown)
    }

    func testReadingAndEditingSelectTheVisibleOutlineRowIndependently() async throws {
        let saved = EditorPreferenceStore.outlineVisible
        defer { EditorPreferenceStore.outlineVisible = saved }
        let host = EditorViewController(document: MarkdownUIDocument(fileURL: URL(fileURLWithPath: "/unused.md")))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let parent = UIViewController()
        window.rootViewController = parent
        window.isHidden = false
        defer { window.isHidden = true }
        parent.addChild(host)
        host.loadViewIfNeeded()
        parent.view.addSubview(host.view)
        host.view.frame = CGRect(x: 0, y: 0, width: 900, height: 500)
        host.traitOverrides.horizontalSizeClass = .regular
        host.didMove(toParent: parent)
        host.view.layoutIfNeeded()
        let controller = host.controller
        let view = controller.textView
        let source = (0..<90).map { "# Section " + String($0) + "\n\nProse.\n\n" }.joined()
        controller.source = source
        host.showOutlinePanel(animated: false)
        let pane = try XCTUnwrap(host.outlineVC)
        let list = try XCTUnwrap(pane.view.subviews.compactMap { $0 as? UICollectionView }.first)
        list.layoutIfNeeded()
        await Task.yield()
        let target = (source as NSString).range(of: "# Section 65").location
        controller.scrollToSourceLocation(target)
        XCTAssertEqual(controller.outlineLocation, target)
        let row = IndexPath(item: 65, section: 0)
        XCTAssertEqual(list.indexPathsForSelectedItems, [row])
        list.layoutIfNeeded()
        XCTAssertTrue(list.indexPathsForVisibleItems.contains(row))
        XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: 0))

        // Drag the document a full screen without changing the native selection.
        controller.scrollViewWillBeginDragging(view)
        view.contentOffset.y += 500
        controller.scrollViewDidScroll(view)
        let section = try XCTUnwrap(controller.parseCache.outline().entry(atOrBefore: controller.outlineLocation))
        XCTAssertGreaterThan(section.location, target)
        let active = try XCTUnwrap(list.indexPathsForSelectedItems?.first)
        XCTAssertEqual(controller.parseCache.outline().entries[active.item], section)
        XCTAssertEqual(view.selectedRange, NSRange(location: 0, length: 0))

        let edit = (source as NSString).range(of: "Prose")
        view.selectedRange = edit
        XCTAssertEqual(controller.outlineLocation, edit.location)
        XCTAssertEqual(list.indexPathsForSelectedItems?.first?.item, 0)
    }

    func testDistantHeadingJumpLandsInTheRequestedSectionOnFirstLayout() async throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 375, height: 600)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(view)
        window.isHidden = false
        defer { window.isHidden = true }
        let source = (0..<700).map { index in
            let prose = String(repeating: "Some long prose 中文 📝. ", count: 1 + index % 7)
            return "Section \(index)\n==========\n\n\(prose)\n\n"
        }.joined()
        controller.source = source
        view.layoutIfNeeded()
        let allowsGaps = view.layoutManager.allowsNonContiguousLayout
        for section in [651, 17, 629] {
            let start = (source as NSString).range(of: "Section \(section)\n").location
            let end = (source as NSString).range(of: "Section \(section + 1)\n").location
            controller.scrollToSourceLocation(start)
            await Task.yield()
            view.layoutIfNeeded()
            XCTAssertEqual(view.layoutManager.allowsNonContiguousLayout, allowsGaps)
            let point = CGPoint(
                x: view.textContainerInset.left + 10,
                y: view.bounds.minY + view.adjustedContentInset.top + 60
            )
            let position = try XCTUnwrap(view.closestPosition(to: point))
            let offset = view.offset(from: view.beginningOfDocument, to: position)
            XCTAssertTrue((start..<end).contains(offset), "Visible source offset \(offset) outside \(start)..<\(end)")
        }
    }

    func testHeadingJumpBringsTheSectionToTheTopAndPreservesTheReadingSelection() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        view.frame = CGRect(x: 0, y: 0, width: 390, height: 500)
        let source = (0..<80).map { "# Section " + String($0) + " 📝\n\nA paragraph below the heading.\n\n" }.joined()
        controller.source = source
        view.layoutIfNeeded()
        let target = (source as NSString).range(of: "# Section 30").location
        let selection = (source as NSString).range(of: "paragraph")
        view.selectedRange = selection
        // The heading's line, which includes the space above its text.
        func headingY() -> CGFloat {
            let glyph = view.layoutManager.glyphIndexForCharacter(at: target)
            return view.layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + view
                .textContainerInset.top
        }
        // The target is already visible at the bottom. Following it should bring
        // its paragraphs into view even when no scrolling is needed to see its title.
        view.contentOffset.y = headingY() - 400
        controller.scrollToSourceLocation(target)
        let distanceFromTop = headingY() - view.bounds.minY - view.adjustedContentInset.top
        XCTAssertGreaterThanOrEqual(distanceFromTop, 0)
        XCTAssertLessThanOrEqual(distanceFromTop, 38)
        XCTAssertEqual(view.selectedRange, selection)
        XCTAssertFalse(view.isFirstResponder)
        XCTAssertEqual(controller.source, source)
        controller.scrollToSourceLocation(source.utf16.count + 100)
        XCTAssertEqual(
            view.contentOffset.y,
            view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom,
            accuracy: 1
        )
        controller.scrollToSourceLocation(-1)
        XCTAssertEqual(view.contentOffset.y, -view.adjustedContentInset.top, accuracy: 1)
    }
}

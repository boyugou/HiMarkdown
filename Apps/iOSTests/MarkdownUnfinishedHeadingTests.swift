import MarkdownCore
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// The iOS editor draws a hairline rule under H1 and H2 headings (matching the
/// macOS editor) so a heading reads as a titled section divider. These pin the
/// geometry seam the draw pass uses: a rule for each H1/H2, none for deeper
/// headings or other blocks, spanning the text column just below the heading.
@MainActor
final class MarkdownUnfinishedHeadingTests: XCTestCase {
    private func laidOutTextView(_ source: String) -> MarkdownTextView {
        let controller = MarkdownEditorController()
        controller.textView.frame = CGRect(x: 0, y: 0, width: 390, height: 800)
        controller.source = source
        controller.textView.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        return controller.textView
    }

    func testUnfinishedHeadingsKeepTheirMarkersInTheReadingView() throws {
        let source = "#\n\n##  \n\n> > #  \n\n## Title"
        let view = laidOutTextView(source)
        for hash in [0, 3, (source as NSString).range(of: "> > #").location + 4] {
            let color = try XCTUnwrap(view.textStorage.attribute(
                .foregroundColor,
                at: hash,
                effectiveRange: nil
            ) as? UIColor)
            XCTAssertGreaterThan(color.cgColor.alpha, 0.5, "the literal marker remains visible at offset \(hash)")
        }
    }

    func testDeletingTheLastLetterShowsTheMarkerAgain() throws {
        let controller = MarkdownEditorController()
        let view = controller.textView
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 700))
        window.windowScene = scene
        window.rootViewController = UIViewController()
        window.rootViewController?.view.addSubview(view)
        view.frame = window.bounds
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        controller.source = "# T"
        XCTAssertTrue(view.becomeFirstResponder())
        view.selectedRange = NSRange(location: 3, length: 0)
        controller.applyRendering(preservingSelection: true)

        view.deleteBackward()

        XCTAssertEqual(controller.source, "# ")
        XCTAssertEqual(view.selectedRange, NSRange(location: 2, length: 0))
        let color = try XCTUnwrap(view.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
        XCTAssertGreaterThan(color.cgColor.alpha, 0.5)
        XCTAssertGreaterThan(view.caretRect(for: view.endOfDocument).height, 8)
    }
}

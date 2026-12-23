import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Which diagram an editor shows while another one is drawn.
@MainActor
final class DiagramRendererTests: XCTestCase {
    private let paper = DiagramLook.paper
    private let night = DiagramLook(palette: ThemePalette(theme: .midnight), bodyFontSize: 17)

    private func finishDrawing() async {
        for _ in 0..<20 { await Task.yield() }
    }

    func testTheOldPictureStaysUntilTheNewOneIsThere() async {
        var asked: [DiagramLook] = []
        var pictures = [SampleDiagram.picture(), SampleDiagram.picture()]
        let renderer = DiagramRenderer { _, look in
            asked.append(look)
            return .drawn(Diagram(picture: pictures.removeFirst(), svg: ""))
        }
        var news = 0
        renderer.onDrawn = { news += 1 }

        XCTAssertNil(renderer.picture(for: "A", look: paper), "nothing to show yet")
        await finishDrawing()
        XCTAssertEqual(news, 1)
        let light = renderer.picture(for: "A", look: paper)
        XCTAssertNotNil(light)

        XCTAssertIdentical(renderer.picture(for: "A", look: night), light, "the theme has changed")
        await finishDrawing()
        XCTAssertEqual(news, 2)
        let dark = renderer.picture(for: "A", look: night)
        XCTAssertNotNil(dark)
        XCTAssertNotIdentical(dark, light)

        XCTAssertIdentical(renderer.picture(for: "A", look: paper), light)
        await finishDrawing()
        XCTAssertEqual(asked, [paper, night], "nothing is drawn twice")
    }

    func testAChangedDiagramDoesNotShowTheOneBeforeIt() async {
        let renderer = DiagramRenderer { _, _ in .drawn(Diagram(picture: SampleDiagram.picture(), svg: "")) }
        _ = renderer.picture(for: "A", look: paper)
        await finishDrawing()
        XCTAssertNil(renderer.picture(for: "B", look: paper))
    }

    func testMermaidComesWithTheApp() {
        XCTAssertNotNil(VendoredResource.url("mermaid.bundle", withExtension: "js"))
    }

    // MARK: The look

    func testEveryThemeHasALookOfItsOwnKind() {
        for theme in EditorTheme.builtInThemes {
            guard let isDark = theme.prefersDarkAppearance else { continue }
            let look = DiagramLook(palette: ThemePalette(theme: theme), bodyFontSize: 17)
            XCTAssertEqual(look.isDark, isDark, theme.name)
            let (page, text) = (look.page.luminance, look.text.luminance)
            XCTAssertGreaterThan((max(page, text) + 0.05) / (min(page, text) + 0.05), 4.5, theme.name)
        }
        XCTAssertNotEqual(paper, night)
        XCTAssertEqual(night.textSize, 16)
    }

    // MARK: The page that draws

    func testThePageHoldsTheColorsAndTheSizeOfTheLook() {
        let html = DiagramPage.html(source: "flowchart LR\n A-->B", look: night, script: "")
        XCTAssertTrue(html.contains(night.text.hex))
        XCTAssertTrue(html.contains("font-size: 16px"))
        XCTAssertTrue(html.contains("default-src 'none'"), "nothing is loaded")
    }

    func testADiagramCannotLeaveItsPlaceInTheScript() {
        let html = DiagramPage.html(source: "flowchart LR\n A[\"</script><!--\"]", look: paper, script: "")
        XCTAssertEqual(html.components(separatedBy: "</script>").count, 3)
        XCTAssertFalse(html.contains("<!--"))
    }

    func testReadsTheThemeThatADiagramNames() {
        XCTAssertEqual(DiagramPage.ownTheme(in: "%%{init: {'theme': 'forest'}}%%\nflowchart LR\n A-->B"), "forest")
        XCTAssertEqual(DiagramPage.ownTheme(in: "%%{ initialize: { \"theme\": \"dark\" } }%%\npie\n \"a\": 1"), "dark")
        XCTAssertEqual(DiagramPage.ownTheme(in: "---\nconfig:\n  theme: neutral\n---\nflowchart LR\n A-->B"), "neutral")
        XCTAssertEqual(DiagramPage.ownTheme(in: "%%{init: {'theme': 'neo-dark'}}%%\npie\n \"a\": 1"), "neo-dark")
        XCTAssertNil(DiagramPage.ownTheme(in: "flowchart LR\n A[theme: dark]-->B"))
        XCTAssertNil(DiagramPage.ownTheme(in: "%%{init: {'flowchart': {'curve': 'basis'}}}%%\nflowchart LR\n A-->B"))
    }
}

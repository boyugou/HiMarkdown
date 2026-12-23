import MarkdownRender
import PlatformKit
import UIKit
import XCTest
@testable import HiMarkdowniOS

/// Temporary: draws whole documents from a JSON list. Never committed.
@MainActor
final class TypeCaptureIOSTests: XCTestCase {
    struct Scenario: Decodable {
        var name: String
        var file: String
        var width: Double?
        var theme: String?
        var dark: Bool?
        var size: Double?
    }

    func testCapture() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let list = environment["TYPE_SCENARIOS"], let output = environment["TYPE_OUTPUT"] else { return }
        for s in try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: URL(fileURLWithPath: list))) {
            try draw(s).write(to: URL(fileURLWithPath: output).appendingPathComponent(s.name + ".png"))
            print("WROTE", s.name)
        }
    }

    private func draw(_ s: Scenario) throws -> Data {
        let theme = EditorTheme.builtInThemes.first { $0.name == s.theme } ?? .system
        let dark = theme.prefersDarkAppearance ?? s.dark ?? false
        let controller = MarkdownEditorController()
        let view = controller.textView
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: s.width ?? 402, height: 874))
        window.windowScene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(view)
        view.frame = window.bounds
        controller.updateRenderSettings(EditorRenderSettings(
            bodyFontSize: s.size ?? 17, lineHeightMultiple: EditorRenderSettings.default.lineHeightMultiple,
            bodyFontName: theme.bodyFontName, codeFontName: theme.codeFontName, palette: ThemePalette(theme: theme)
        ))
        controller.source = try String(contentsOf: URL(fileURLWithPath: s.file), encoding: .utf8)
        view.layoutIfNeeded()
        controller.applyRendering(preservingSelection: false)
        view.layoutManager.ensureLayout(for: view.textContainer)
        let height = ceil(view.layoutManager.usedRect(for: view.textContainer).height)
            + view.textContainerInset.top + view.textContainerInset.bottom
        window.frame.size.height = height
        view.frame.size.height = height
        for _ in 0..<5 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            view.layoutIfNeeded()
        }
        controller.applyRendering(preservingSelection: false)
        view.setNeedsDisplay()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let size = CGSize(width: view.bounds.width, height: height)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            view.traitCollection.performAsCurrent {
                (view.backgroundColor ?? .systemBackground).resolvedColor(with: view.traitCollection).setFill()
                context.fill(CGRect(origin: .zero, size: size))
                view.layer.render(in: context.cgContext)
            }
        }
        window.isHidden = true
        return try XCTUnwrap(image.pngData())
    }
}

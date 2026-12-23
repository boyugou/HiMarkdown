import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Temporary: draws whole documents from a JSON list. Never committed.
@MainActor
final class TypeCaptureTests: XCTestCase {
    struct Scenario: Decodable {
        var name: String
        var file: String
        var width: Double?
        var theme: String?
        var dark: Bool?
        var size: Double?
        var column: Double?
        var full: Bool?
        var focus: Bool?
        var numbers: Bool?
        var caret: String?
        var select: Bool?
        var top: Double?
        var height: Double?
        var scale: Double?
        var dump: Bool?
        var rtl: Bool?
    }

    func testCapture() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let list = environment["TYPE_SCENARIOS"], let output = environment["TYPE_OUTPUT"] else { return }
        let only = environment["TYPE_ONLY"]
        for s in try JSONDecoder().decode([Scenario].self, from: Data(contentsOf: URL(fileURLWithPath: list))) {
            if let only, !only.split(separator: ",").contains(where: { s.name.contains($0) }) { continue }
            let data = try draw(s)
            try data.write(to: URL(fileURLWithPath: output).appendingPathComponent(s.name + ".png"))
            print("WROTE", s.name)
        }
    }

    private func draw(_ s: Scenario) throws -> Data {
        let theme = EditorTheme.builtInThemes.first { $0.name == s.theme } ?? .system
        let dark = theme.prefersDarkAppearance ?? s.dark ?? false
        let look = try XCTUnwrap(NSAppearance(named: dark ? .darkAqua : .aqua))
        NSApplication.shared.appearance = look
        let width = s.width ?? 800
        let frame = NSRect(x: 0, y: 0, width: width, height: 900)
        let container = MarkdownTextViewContainer(frame: frame)
        let window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = look
        window.contentView = container
        window.setContentSize(frame.size)
        container.applyLayoutOptions(EditorLayoutOptions(
            preferredLineWidth: s.column ?? EditorPreferences.defaultEditorWidth,
            centersTextColumn: true, usesFullWidth: s.full ?? false
        ))
        container.renderSettings = EditorRenderSettings(
            bodyFontSize: s.size ?? 17, lineHeightMultiple: EditorRenderSettings.default.lineHeightMultiple,
            showsCodeBlockLineNumbers: s.numbers ?? false,
            bodyFontName: theme.bodyFontName, codeFontName: theme.codeFontName,
            palette: ThemePalette(theme: theme),
            isRightToLeftInterface: s.rtl ?? false
        )
        let url = URL(fileURLWithPath: s.file)
        container.documentURL = url
        container.updateText(try String(contentsOf: url, encoding: .utf8))
        container.layoutSubtreeIfNeeded()
        container.applyMarkdownRendering(preservingSelection: true)
        let view = container.textView
        if let caret = s.caret {
            let range = (view.string as NSString).range(of: caret)
            view.setSelectedRange(s.select == true ? range : NSRange(location: range.location, length: 0))
            window.makeFirstResponder(view)
        }
        if s.focus == true { container.focusMode = true }
        for _ in 0..<12 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            window.layoutIfNeeded()
        }
        let layout = try XCTUnwrap(view.layoutManager)
        layout.delegate = container.spellCheckLayoutDelegate
        layout.ensureLayout(for: try XCTUnwrap(view.textContainer))
        view.sizeToFit()
        if s.dump == true { dump(view) }
        let bounds = NSRect(
            x: 0,
            y: s.top ?? 0,
            width: view.bounds.width,
            height: s.height ?? (view.bounds.height - (s.top ?? 0))
        )
        let scale = CGFloat(s.scale ?? 2)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = bounds.size
        view.cacheDisplay(in: bounds, to: bitmap)
        window.contentView = nil
        window.close()
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    private func dump(_ view: NSTextView) {
        guard let storage = view.textStorage, let layout = view.layoutManager else { return }
        let text = storage.string as NSString
        var location = 0
        while location < text.length {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            let glyphs = layout.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
            let rect = glyphs.length > 0
                ? layout.lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
                : .zero
            let used = glyphs.length > 0
                ? layout.lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
                : .zero
            print(
                "LINE",
                String(
                    format: "y=%.1f h=%.1f uy=%.1f uh=%.1f x=%.1f base=%.1f",
                    rect.minY,
                    rect.height,
                    used.minY,
                    used.height,
                    used.minX,
                    glyphs.length > 0 ? layout.location(forGlyphAt: glyphs.location).y : 0
                ),
                text.substring(with: line).prefix(40).debugDescription
            )
            location = NSMaxRange(line)
        }
    }
}

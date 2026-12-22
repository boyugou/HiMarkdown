import AppKit
import SwiftUI
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// Pictures of the Mac window for the store gallery. `script/store_gallery.sh`
/// runs this once for each language. Without its settings it does nothing. The
/// window is drawn offscreen and never appears on the desktop.
@MainActor
final class StoreGalleryCaptureTests: XCTestCase {
    private struct Card: Decodable {
        let notebook, survey, forecast, folder, cell, typed: String
    }

    private static let windowSize = NSSize(width: 1180, height: 740)

    func testCaptureTheMacWindowForTheStore() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let output = environment["HIMARKDOWN_GALLERY_OUTPUT"],
              let language = environment["HIMARKDOWN_GALLERY_LANGUAGE"]
        else { return }
        let gallery = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Packaging/Gallery")
        let card = try JSONDecoder().decode(
            Card.self, from: Data(contentsOf: gallery.appendingPathComponent(language + ".json"))
        )
        // The sidebar shows the name of the folder.
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = parent.appendingPathComponent(card.folder)
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: gallery.appendingPathComponent(language), to: folder)
        defer { try? FileManager.default.removeItem(at: parent) }
        let appearance = NSApplication.shared.appearance
        defer { NSApplication.shared.appearance = appearance }

        func save(_ name: String, _ window: GalleryWindow) throws {
            let file = URL(fileURLWithPath: output).appendingPathComponent("\(language)-mac-\(name).png")
            try window.png(pixelsPerPoint: 2).write(to: file)
        }

        let edit = try GalleryWindow(
            folder: folder,
            file: card.notebook,
            sidebar: true,
            outline: false,
            size: Self.windowSize
        )
        await edit.settle()
        let editor = try await edit.editCell(card.cell)
        editor.insertText(card.typed, replacementRange: NSRange(location: card.cell.utf16.count, length: 0))
        await edit.settle()
        try save("edit", edit)

        let outline = try GalleryWindow(
            folder: folder,
            file: card.survey,
            sidebar: true,
            outline: true,
            size: Self.windowSize
        )
        await outline.settle()
        try save("outline", outline)

        let source = try GalleryWindow(
            folder: folder, file: card.notebook, sidebar: true, outline: false, size: Self.windowSize
        )
        overridePreference(EditorPreferences.sourceCodeModeKey, with: true)
        await source.settle()
        try save("source", source)
        overridePreference(EditorPreferences.sourceCodeModeKey, with: false)

        // The side columns of a window that is not on the screen draw dark text
        // on a dark background, so this picture shows the page alone.
        let diagrams = try GalleryWindow(
            folder: folder, file: card.forecast, sidebar: false, outline: false, size: Self.windowSize, dark: true
        )
        await diagrams.settle(seconds: 8)
        try save("diagrams", diagrams)
    }
}

/// The app's window with a folder in the sidebar and one open document.
@MainActor
private final class GalleryWindow {
    private let window: ActiveWindow
    private let look: NSAppearance?

    init(folder: URL, file: String, sidebar: Bool, outline: Bool, size: NSSize, dark: Bool = false) throws {
        let url = folder.appendingPathComponent(file)
        let text = try String(contentsOf: url, encoding: .utf8)
        let nodes = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { WorkspaceFileNode(url: $0, name: $0.lastPathComponent, isDirectory: false, children: nil) }
        let document = MarkdownDocument(
            displayName: file, text: text, fileURL: url, savedText: text, loadedFileModificationDate: nil
        )
        look = NSAppearance(named: dark ? .darkAqua : .aqua)
        NSApplication.shared.appearance = look
        var values = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        values[EditorPreferences.outlineVisibleKey] = outline
        UserDefaults.standard.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
        let controller = NSHostingController(rootView: GalleryRoot(
            workspace: MarkdownDocumentWorkspace(initial: document),
            folder: WorkspaceFolder(url: folder, nodes: nodes, bookmarkURL: folder),
            columns: sidebar ? .all : .detailOnly
        ))
        controller.sceneBridgingOptions = [.all]
        window = ActiveWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = look
        window.contentViewController = controller
        window.setContentSize(size)
    }

    func settle(seconds: Double = 1.5) async {
        for _ in 0..<Int(seconds * 10) {
            try? await Task.sleep(for: .milliseconds(100))
            window.layoutIfNeeded()
            if let frame = window.contentView?.superview { useQuietControls(in: frame) }
        }
    }

    /// Opens the table cell with this text and returns its editor.
    func editCell(_ text: String) async throws -> NSTextView {
        func textView(in view: NSView) -> MarkdownTextView? {
            (view as? MarkdownTextView) ?? view.subviews.lazy.compactMap(textView).first
        }
        let view = try XCTUnwrap(window.contentView.flatMap(textView))
        let storage = try XCTUnwrap(view.textStorage)
        let table = try XCTUnwrap((0..<storage.length).first {
            storage.attribute(.hiMarkdownBlockImageGlyph, at: $0, effectiveRange: nil) != nil
        })
        XCTAssertTrue(view.openTableCellEditor(carrierLocation: table, displayRow: 2, displayColumn: 1))
        await settle(seconds: 0.2)
        let editor = try XCTUnwrap(view.activeTableCellField?.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.string, text)
        return editor
    }

    func png(pixelsPerPoint scale: CGFloat) throws -> Data {
        XCTAssertFalse(window.isVisible)
        let frame = try XCTUnwrap(window.contentView?.superview)
        drawWithoutTheWindowServer(frame)
        window.displayIfNeeded()
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(frame.bounds.width * scale),
            pixelsHigh: Int(frame.bounds.height * scale),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB,
            bytesPerRow: 0, bitsPerPixel: 0
        )?.retagging(with: .sRGB))
        bitmap.size = frame.bounds.size
        frame.cacheDisplay(in: frame.bounds, to: bitmap)
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        if look?.name == .aqua { redrawWhiteSymbols(in: frame) }
        return try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
    }

    /// Without the window server, the sidebar button and the icon of the selected
    /// document are drawn white on a light background.
    private func redrawWhiteSymbols(in view: NSView) {
        let place = view.convert(view.bounds, to: nil)
        if String(describing: type(of: view)).hasPrefix("ToolbarItemHostingView"), place.maxX < 240 {
            draw("sidebar.left", over: place, size: 17, color: .labelColor, background: .clear)
        } else if let row = view as? NSTableRowView, row.isSelected, place.maxX <= 240 {
            let icon = NSRect(x: place.minX + 16, y: place.midY - 8, width: 14, height: 16)
            draw(
                "doc.text", over: icon, size: 11.5, color: .labelColor.withAlphaComponent(0.6),
                background: .unemphasizedSelectedContentBackgroundColor
            )
        }
        view.subviews.forEach(redrawWhiteSymbols)
    }

    private func draw(_ symbol: String, over place: NSRect, size: CGFloat, color: NSColor, background: NSColor) {
        look?.performAsCurrentDrawingAppearance {
            background.setFill()
            place.fill()
            let style = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
                .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(style) else { return XCTFail("No symbol \(symbol)") }
            image.draw(in: NSRect(
                x: place.midX - image.size.width / 2, y: place.midY - image.size.height / 2,
                width: image.size.width, height: image.size.height
            ))
        }
    }

    /// The keyboard is in the document, so the sidebar shows a gray selection.
    /// Scroll bars appear only while scrolling, as with a trackpad.
    private func useQuietControls(in view: NSView) {
        if let row = view as? NSTableRowView, row.isEmphasized { row.isEmphasized = false }
        if let scroll = view as? NSScrollView, scroll.scrollerStyle != .overlay { scroll.scrollerStyle = .overlay }
        view.subviews.forEach(useQuietControls)
    }

    /// The window server mixes materials with what is behind them. Without it
    /// they stay transparent or black, so they get their plain colors here.
    private func drawWithoutTheWindowServer(_ view: NSView) {
        if view.effectiveAppearance.allowsVibrancy { view.appearance = look }
        if let effect = view as? NSVisualEffectView, effect.material == .selection, let row = effect.superview {
            let box = NSBox(frame: effect.frame)
            box.boxType = .custom
            box.borderWidth = 0
            box.cornerRadius = 8
            box.fillColor = .unemphasizedSelectedContentBackgroundColor
            row.addSubview(box, positioned: .above, relativeTo: effect)
            effect.isHidden = true
        }
        view.subviews.forEach(drawWithoutTheWindowServer)
    }
}

private struct GalleryRoot: View {
    @State var workspace: MarkdownDocumentWorkspace
    let folder: WorkspaceFolder
    @State var columns: NavigationSplitViewVisibility

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(
                workspace: workspace, onSelectDocument: { _ in }, onAddDocument: {}, onCloseDocument: { _ in },
                workspaceFolder: folder
            )
        } detail: {
            EditorWorkspaceView(
                document: Binding(get: { workspace.activeDocument }, set: { workspace.activeDocument = $0 }),
                openDocumentSessionIDs: Set(workspace.documents.map(\.sessionID)),
                saveConflictCopy: {}, revertConflict: {}
            )
        }
    }
}

/// Draws like the active window although it never reaches the screen.
private final class ActiveWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(hasKeyAppearance) var drawsAsKey: Bool { true }
    @objc(hasMainAppearance) var drawsAsMain: Bool { true }
    @objc(_hasActiveAppearance) var drawsAsActive: Bool { true }
    @objc(_hasActiveAppearanceIgnoringKeyFocus) var drawsAsActiveIgnoringFocus: Bool { true }
}

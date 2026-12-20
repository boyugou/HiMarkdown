import AppKit

/// A full-window lightbox shown when the user double-clicks a rendered image
/// preview. It dims the editor and displays the image fit to the window; a click
/// anywhere or the Escape key dismisses it. The overlay is a child window of the
/// editor window, so it tracks the window's position and closes with it.
@MainActor
final class MarkdownImageZoomOverlay {
    private static var current: MarkdownImageZoomOverlay?

    private let panel: KeyablePanel
    private weak var parentWindow: NSWindow?

    /// Presents `image` as a lightbox over `view`'s window, replacing any overlay
    /// already on screen. `altText` is the image's Markdown alt text (may be
    /// empty); it becomes the lightbox's VoiceOver label.
    static func present(image: NSImage, altText: String, over view: NSView) {
        guard let window = view.window else { return }
        current?.dismiss()
        let overlay = MarkdownImageZoomOverlay(image: image, altText: altText, parent: window)
        current = overlay
        overlay.show()
    }

    private init(image: NSImage, altText: String, parent: NSWindow) {
        parentWindow = parent
        panel = KeyablePanel(
            contentRect: parent.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.isMovable = false
        let content = ZoomContentView(
            frame: NSRect(origin: .zero, size: parent.frame.size),
            image: image,
            altText: altText
        )
        content.onDismiss = { [weak self] in self?.dismiss() }
        panel.contentView = content
    }

    private func show() {
        guard let parentWindow else { return }
        parentWindow.addChildWindow(panel, ordered: .above)
        panel.setFrame(parentWindow.frame, display: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(panel.contentView)
        // Move VoiceOver focus to the image so it announces the alt text and the
        // dismiss hint instead of landing on a silent borderless window.
        if let content = panel.contentView {
            NSAccessibility.post(element: content, notification: .focusedUIElementChanged)
        }
    }

    private func dismiss() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        if MarkdownImageZoomOverlay.current === self {
            MarkdownImageZoomOverlay.current = nil
        }
    }

    /// A borderless panel must opt in to becoming key to receive the Escape key.
    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    private final class ZoomContentView: NSView {
        private let image: NSImage
        var onDismiss: (() -> Void)?

        init(frame frameRect: NSRect, image: NSImage, altText: String) {
            self.image = image
            super.init(frame: frameRect)
            // Without this the borderless lightbox window announces nothing to
            // VoiceOver. Expose it as an image with the alt text as its label and
            // a dismiss hint, so an assistive-tech user knows what is shown and
            // how to leave.
            setAccessibilityElement(true)
            setAccessibilityRole(.image)
            let trimmedAlt = altText.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = trimmedAlt.isEmpty ? L("Image") : trimmedAlt
            setAccessibilityLabel(label)
            setAccessibilityHelp(L("Press Escape to close."))
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override var acceptsFirstResponder: Bool { true }

        override func draw(_ dirtyRect: NSRect) {
            NSColor.black.withAlphaComponent(0.8).setFill()
            bounds.fill()
            guard image.size.width > 0, image.size.height > 0 else { return }
            // Fit within 90% of the window, never upscaling past the image's own
            // pixels, so a small image stays crisp instead of being blown up.
            let maxWidth = bounds.width * 0.9
            let maxHeight = bounds.height * 0.9
            let scale = min(1, min(maxWidth / image.size.width, maxHeight / image.size.height))
            let drawn = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            let rect = NSRect(
                x: (bounds.width - drawn.width) / 2,
                y: (bounds.height - drawn.height) / 2,
                width: drawn.width,
                height: drawn.height
            )
            image.draw(in: rect, from: NSRect(origin: .zero, size: image.size), operation: .sourceOver, fraction: 1)
        }

        override func mouseDown(with event: NSEvent) {
            onDismiss?()
        }

        override func keyDown(with event: NSEvent) {
            if event.keyCode == 53 {  // Escape
                onDismiss?()
            } else {
                super.keyDown(with: event)
            }
        }
    }
}

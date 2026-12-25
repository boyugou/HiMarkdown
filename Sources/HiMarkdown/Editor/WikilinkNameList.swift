import AppKit
import EditorKit
import SwiftUI

/// The list of pages and headings below the caret while `[[` is written. The text keeps
/// the keyboard: the arrow keys move through the list, Return or Tab writes the name, and
/// Escape closes it.
@MainActor
final class WikilinkNameList {
    let completion = MarkdownWikilinkCompletion()
    private unowned let editor: MarkdownTextView
    private var panel: WikilinkNamePanel?
    private var windowLeavesFront: (any NSObjectProtocol)?
    /// The list stays above the line while it gets shorter.
    private var isAbove = false

    init(editor: MarkdownTextView) {
        self.editor = editor
        completion.loadNames = { [weak editor] in await editor?.markdownContainer?.folderLinks?.names() }
        completion.loadText = { [weak editor] in await editor?.markdownContainer?.folderLinks?.text($0) }
        completion.onChange = { [weak self] in
            self?.place()
            self?.announceSelection()
        }
    }

    /// While an input method composes, the text is not final and the list waits.
    func update(isWriting: Bool) {
        guard !editor.hasMarkedText(), let text = editor.textStorage?.mutableString else { return }
        let caret = editor.selectedRange()
        guard caret.length == 0, editor.selectedRanges.count == 1, editor.isEditable, !editor.isPerformingPaste,
              let container = editor.markdownContainer else { return completion.close() }
        // This runs with every key, so what is quick to find out comes first.
        let brackets = isWriting ? MarkdownWikilinkBrackets.edit(in: text, caret: caret.location) : nil
        if brackets != nil || isWriting && MarkdownWikilinkDraft(in: text, caret: caret.location) != nil {
            guard container.lineTakesLinks(at: caret.location) else { return completion.close() }
        }
        if let brackets { apply(brackets, in: container) }
        completion.update(source: text, caret: editor.selectedRange().location, isWriting: isWriting)
    }

    /// Takes the keys that belong to the list while it is open.
    func perform(_ selector: Selector) -> Bool {
        guard !completion.suggestions.isEmpty, !editor.hasMarkedText() else { return false }
        switch selector {
        case #selector(NSResponder.moveDown(_:)): completion.moveSelection(by: 1)
        case #selector(NSResponder.moveUp(_:)): completion.moveSelection(by: -1)
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)): return choose()
        case #selector(NSResponder.cancelOperation(_:)), #selector(NSTextView.complete(_:)): completion.dismiss()
        default: return false
        }
        return true
    }

    @discardableResult
    func choose(_ index: Int? = nil) -> Bool {
        guard let edit = completion.edit(choosing: index),
              let container = editor.markdownContainer else { return false }
        completion.close()
        apply(edit, in: container)
        return true
    }

    /// Undo takes only this back and leaves what was typed.
    private func apply(_ edit: MarkdownInlineEdit, in container: MarkdownTextViewContainer) {
        editor.breakUndoCoalescing()
        container.applyStructuredReplacements(
            [(range: edit.replacementRange, replacement: edit.replacementString)],
            selectedRangeAfterEdit: edit.selectedRangeAfterEdit, actionName: "Insert Link"
        )
    }

    /// Shows the list below the start of the name, or above it where the screen ends.
    func place() {
        guard panel != nil || completion.isActive else { return }
        guard let location = completion.location, let window = editor.window, window.isVisible,
              let screen = window.screen else { return hide() }
        let line = editor.firstRect(forCharacterRange: NSRange(location: location, length: 0), actualRange: nil)
        let visible = window.convertToScreen(editor.convert(editor.visibleRect, to: nil))
        guard line.height > 0, visible.insetBy(dx: 0, dy: -1).contains(CGPoint(x: visible.midX, y: line.midY)) else {
            return hide()
        }
        let panel = panel ?? WikilinkNamePanel()
        self.panel = panel
        panel.appearance = editor.effectiveAppearance
        let size = panel.show(completion) { [weak self] in self?.choose($0) }
        let space = screen.visibleFrame.insetBy(dx: 4, dy: 4)
        var frame = CGRect(
            x: line.minX - WikilinkNameRows.textInset, y: line.minY - 5 - size.height,
            width: size.width, height: size.height
        )
        isAbove = isAbove || frame.minY < space.minY
        if isAbove { frame.origin.y = line.maxY + 5 }
        frame.origin.x = max(space.minX, min(frame.minX, space.maxX - frame.width))
        panel.setFrame(frame, display: true)
        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
            windowLeavesFront = NotificationCenter.default.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in MainActor.assumeIsolated { self?.completion.close() } }
        }
    }

    private func hide() {
        guard let panel else { return }
        windowLeavesFront.map(NotificationCenter.default.removeObserver)
        windowLeavesFront = nil
        isAbove = false
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
    }

    /// The keyboard focus stays in the text, so VoiceOver is told what is selected.
    private func announceSelection() {
        guard NSWorkspace.shared.isVoiceOverEnabled, let window = editor.window,
              completion.suggestions.indices.contains(completion.selection) else { return }
        let suggestion = completion.suggestions[completion.selection]
        NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
            .announcement: ([suggestion.title] + suggestion.folders.suffix(1)).joined(separator: ", "),
            .priority: NSAccessibilityPriorityLevel.high.rawValue
        ])
    }
}

/// Never takes the keyboard from the text.
private final class WikilinkNamePanel: NSPanel {
    private let host = NSHostingView(rootView: WikilinkNameRows())

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true
        )
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = true
        let surface = NSVisualEffectView()
        surface.material = .menu
        surface.state = .active
        surface.maskImage = Self.mask
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        surface.addSubview(host)
        contentView = surface
        setAccessibilityLabel(L("Pages"))
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func show(_ completion: MarkdownWikilinkCompletion, choose: @escaping (Int) -> Void) -> CGSize {
        host.rootView = WikilinkNameRows(
            suggestions: completion.suggestions, selection: completion.selection, query: completion.query,
            choose: choose
        )
        return WikilinkNameRows.size(of: completion.suggestions)
    }

    /// Stretched, so that the shadow follows the corners.
    private static let mask: NSImage = {
        let radius = WikilinkNameRows.cornerRadius, side = 2 * radius + 1
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) {
            NSColor.black.setFill()
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()
}

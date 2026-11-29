import AppKit
import SwiftUI

struct WindowDocumentState: Equatable {
    let title: String
    let representedURL: URL?
    let isDocumentEdited: Bool

    init(document: MarkdownDocument) {
        title = document.displayedTitle
        representedURL = document.isAutosavedUntitled ? nil : document.fileURL
        isDocumentEdited = document.needsUserSaveDecision
    }
}

struct WindowDocumentStateView: NSViewRepresentable {
    let state: WindowDocumentState

    func makeNSView(context: Context) -> WindowDocumentStateNSView {
        WindowDocumentStateNSView()
    }

    func updateNSView(_ nsView: WindowDocumentStateNSView, context: Context) {
        nsView.state = state
        nsView.applyStateToWindow()
    }
}

final class WindowDocumentStateNSView: NSView {
    var state: WindowDocumentState?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyStateToWindow()
    }

    func applyStateToWindow() {
        guard let state, let window else {
            return
        }

        window.title = state.title
        window.representedURL = state.representedURL
        window.isDocumentEdited = state.isDocumentEdited
    }
}

private struct WindowDocumentStateModifier: ViewModifier {
    let document: MarkdownDocument

    func body(content: Content) -> some View {
        content.background(
            WindowDocumentStateView(state: WindowDocumentState(document: document))
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

extension View {
    func windowDocumentState(for document: MarkdownDocument) -> some View {
        modifier(WindowDocumentStateModifier(document: document))
    }
}

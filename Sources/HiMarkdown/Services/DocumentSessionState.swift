import Foundation

struct DocumentSessionState: Equatable {
    private(set) var hasEnteredEditor: Bool

    init(hasEnteredEditor: Bool = false) {
        self.hasEnteredEditor = hasEnteredEditor
    }

    mutating func markEnteredEditor() {
        hasEnteredEditor = true
    }

    func shouldShowWelcome(for document: MarkdownDocument) -> Bool {
        !hasEnteredEditor && WelcomeViewVisibility.shouldShowWelcome(for: document)
    }
}

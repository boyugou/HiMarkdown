import Foundation

/// A tab-bound request whose source range is resolved from the live editor
/// text. The view consumes it once, after the destination has a layout.
@MainActor
final class WorkspaceHeadingReveal {
    let sessionID: UUID
    private var fragment: String?

    init(sessionID: UUID, fragment: String) {
        self.sessionID = sessionID
        self.fragment = fragment
    }

    func isPending(for sessionID: UUID?) -> Bool {
        self.sessionID == sessionID && fragment != nil
    }

    func cancel() {
        fragment = nil
    }

    func take(for sessionID: UUID?) -> String? {
        guard isPending(for: sessionID) else { return nil }
        defer { cancel() }
        return fragment
    }
}

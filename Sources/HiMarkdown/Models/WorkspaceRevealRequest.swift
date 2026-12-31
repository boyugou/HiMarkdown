import Foundation

enum WorkspaceDestination: Sendable, Equatable {
    case heading(String)
    case search(WorkspaceSearchMatch)
}

/// A tab-bound request whose source range is resolved from the live editor
/// text. The view consumes it once, after the destination has a layout.
@MainActor
final class WorkspaceRevealRequest {
    let sessionID: UUID
    private var destination: WorkspaceDestination?

    init(sessionID: UUID, destination: WorkspaceDestination) {
        self.sessionID = sessionID
        self.destination = destination
    }

    func isPending(for sessionID: UUID?) -> Bool {
        self.sessionID == sessionID && destination != nil
    }

    func cancel() {
        destination = nil
    }

    func take(for sessionID: UUID?) -> WorkspaceDestination? {
        guard isPending(for: sessionID) else { return nil }
        defer { cancel() }
        return destination
    }
}

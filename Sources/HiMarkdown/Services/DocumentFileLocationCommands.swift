import AppKit
import Foundation

enum DocumentFileLocationCommands {
    @discardableResult
    static func revealInFinder(
        documentURL: URL?,
        reveal: ([URL]) -> Void = { NSWorkspace.shared.activateFileViewerSelecting($0) }
    ) -> Bool {
        guard let documentURL else {
            return false
        }

        reveal([documentURL])
        return true
    }

    @discardableResult
    static func share(
        documentURL: URL?,
        share: (URL) -> Void
    ) -> Bool {
        guard let documentURL else {
            return false
        }

        share(documentURL)
        return true
    }
}

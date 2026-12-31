import Foundation

extension WorkspaceQuickOpen {
    struct Request: Equatable, Sendable {
        let folder: Folder
        let query: String
    }

    /// Arrow keys and Return can arrive before the matching rows. Keep
    /// those keystrokes with their query, never with a previous result.
    struct Selection {
        private var request: Request?
        private var ready = false
        private var submitWhenReady = false
        private var index = 0
        private var urls: [URL] = []
        private(set) var sections: [Section] = []

        func isShowing(_ request: Request) -> Bool {
            ready && self.request == request
        }

        var selectedURL: URL? {
            guard ready, urls.indices.contains(index) else { return nil }
            return urls[index]
        }

        mutating func begin(_ request: Request) {
            guard self.request != request else { return }
            if self.request?.folder != request.folder { sections = [] }
            self.request = request
            ready = false
            submitWhenReady = false
            index = 0
        }

        mutating func move(_ delta: Int, for request: Request) {
            begin(request)
            guard !submitWhenReady else { return }
            index = max(0, min(index + delta, ready ? urls.count - 1 : displayLimit - 1))
        }

        mutating func submit(_ request: Request) -> URL? {
            begin(request)
            submitWhenReady = !ready
            return selectedURL
        }

        mutating func cancel() {
            submitWhenReady = false
        }

        mutating func show(_ sections: [Section], for request: Request) -> URL? {
            guard self.request == request else { return nil }
            self.sections = sections
            urls = sections.flatMap { $0.files.map(\.url) }
            index = max(0, min(index, urls.count - 1))
            ready = true
            defer { submitWhenReady = false }
            return submitWhenReady ? selectedURL : nil
        }
    }
}

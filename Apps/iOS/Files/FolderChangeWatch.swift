import Foundation

/// Reports when a file is added to, removed from or renamed in a folder, such as
/// a document saved there from the Files app. Changes that arrive together are
/// reported once.
@MainActor
final class FolderChangeWatch {
    private let source: DispatchSourceFileSystemObject
    private var pending: Task<Void, Never>?

    init?(_ folder: URL, onChange: @escaping @MainActor () -> Void) {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return nil }
        source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: .write,
            queue: .main
        )
        source.setCancelHandler { close(descriptor) }
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                self?.pending?.cancel()
                self?.pending = Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    if !Task.isCancelled { onChange() }
                }
            }
        }
        source.resume()
    }

    deinit {
        pending?.cancel()
        source.cancel()
    }
}

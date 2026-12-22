import Foundation

enum OpenDocumentFileWatch {
    enum Event: Sendable, Equatable {
        case ready
        case changed
        case invalidated
    }

    private static let queue = DispatchQueue(label: "himarkdown.open-document-watch", qos: .utility)

    /// The descriptor follows the file, not the path. An atomic replacement
    /// invalidates this stream so the caller can observe the new file at the
    /// same path. Scope stays active until the descriptor has been closed.
    static func events(at url: URL) -> AsyncStream<Event> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            queue.async {
                let scoped = url.startAccessingSecurityScopedResource()
                let descriptor = open(url.path, O_EVTONLY)
                guard descriptor >= 0 else {
                    if scoped { url.stopAccessingSecurityScopedResource() }
                    continuation.finish()
                    return
                }
                let invalidation: DispatchSource.FileSystemEvent = [.rename, .delete, .revoke]
                let source = DispatchSource.makeFileSystemObjectSource(
                    fileDescriptor: descriptor, eventMask: [.write, .extend, .attrib, .link, invalidation],
                    queue: queue
                )
                source.setCancelHandler {
                    close(descriptor)
                    if scoped { url.stopAccessingSecurityScopedResource() }
                }
                source.setEventHandler {
                    if source.data.isDisjoint(with: invalidation) {
                        continuation.yield(.changed)
                    } else {
                        continuation.yield(.invalidated)
                        continuation.finish()
                    }
                }
                continuation.onTermination = { _ in source.cancel() }
                // Changes are reported only from here on. `resume` returns earlier.
                source.setRegistrationHandler { continuation.yield(.ready) }
                source.resume()
            }
        }
    }
}

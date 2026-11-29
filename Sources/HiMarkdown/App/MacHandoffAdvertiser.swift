import AppKit
import PlatformKit

/// Advertises a window's open document for Handoff to another device. When a
/// continuing device (an iPad) pulls the activity's continuation stream, the
/// document's current content is sent over it (PlatformKit's shared transfer),
/// so the document travels even though its file lives only on this Mac. One per
/// editor window; the SwiftUI `.userActivity` modifier marks it current when the
/// window is key.
final class MacHandoffAdvertiser: NSObject, NSUserActivityDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var payload: MarkdownHandoffPayload?

    /// Refreshes the advertised document (name + live content). Cheap to call on
    /// every edit — `String` is copy-on-write, so this is a reference bump.
    func update(fileName: String, contents: String) {
        lock.withLock { payload = MarkdownHandoffPayload(fileName: fileName, contents: contents) }
    }

    /// Configures the activity SwiftUI advertises: continuation streams, the
    /// shared delegate (self), and a title/name for the receiver to show before
    /// the stream completes.
    func configure(_ activity: NSUserActivity) {
        let snapshot = lock.withLock { payload }
        activity.isEligibleForHandoff = true
        activity.supportsContinuationStreams = true
        activity.delegate = self
        if let snapshot {
            activity.title = (snapshot.fileName as NSString).deletingPathExtension
            activity.userInfo = [MarkdownHandoffPayload.fileNameKey: snapshot.fileName]
        }
    }

    nonisolated func userActivity(
        _ userActivity: NSUserActivity,
        didReceive inputStream: InputStream,
        outputStream: OutputStream
    ) {
        guard let data = lock.withLock({ payload })?.encoded() else { return }
        let box = HandoffStreamBox(stream: outputStream)
        DispatchQueue.global(qos: .userInitiated).async {
            MarkdownHandoffStream.send(data, over: box.stream)
        }
    }
}

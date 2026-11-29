import UIKit
import PlatformKit

/// Handoff: an open document publishes an `NSUserActivity` so editing can
/// continue on another device. Because the My Files store is local (the app
/// opens files in place rather than holding a shared cloud container), a file
/// URL is not portable across devices — so the activity advertises a
/// continuation stream and the receiving device pulls the document's CONTENT
/// over it (PlatformKit's `MarkdownHandoffPayload` / `MarkdownHandoffStream`),
/// writes it into its own store, and opens it. A file that already resolves on
/// the receiving device (an in-place iCloud item at the same path) is opened
/// directly as a fast path. The activity type is shared with the Mac app and
/// declared in `NSUserActivityTypes`, so an iPad and a Mac hand off to each
/// other in both directions.
enum MarkdownHandoff {
    static let activityType = MarkdownHandoffPayload.activityType
    static let fileURLKey = "fileURL"

    /// The local file URL an incoming activity refers to, when it resolves on
    /// this device (the iCloud same-path fast path); nil otherwise.
    static func fileURL(from activity: NSUserActivity) -> URL? {
        guard activity.activityType == activityType,
              let string = activity.userInfo?[fileURLKey] as? String,
              let url = URL(string: string) else { return nil }
        return url
    }
}

extension EditorViewController {
    func makeHandoffActivity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: MarkdownHandoff.activityType)
        activity.title = documentFileURL.deletingPathExtension().lastPathComponent
        activity.isEligibleForHandoff = true
        activity.supportsContinuationStreams = true
        activity.userInfo = [
            MarkdownHandoff.fileURLKey: documentFileURL.absoluteString,
            MarkdownHandoffPayload.fileNameKey: documentFileURL.lastPathComponent
        ]
        activity.delegate = self
        return activity
    }
}

extension EditorViewController: NSUserActivityDelegate {
    nonisolated func userActivity(
        _ userActivity: NSUserActivity,
        didReceive inputStream: InputStream,
        outputStream: OutputStream
    ) {
        // Originating side: the continuing device connected and wants the
        // document. Snapshot the live content on the main actor (NSUserActivity
        // delivers this on the main thread), then pump it over the output stream
        // off-main.
        let data = MainActor.assumeIsolated {
            MarkdownHandoffPayload(fileName: documentFileURL.lastPathComponent, contents: controller.source).encoded()
        }
        let box = HandoffStreamBox(stream: outputStream)
        DispatchQueue.global(qos: .userInitiated).async {
            MarkdownHandoffStream.send(data, over: box.stream)
        }
    }
}

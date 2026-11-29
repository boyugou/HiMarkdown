import AppKit
import PlatformKit

extension AppDelegate {
    /// Handoff: continue a document handed off from another device (an iPad).
    /// The document's content is pulled over the activity's continuation stream
    /// (the file lives on the other device), written to a temporary file, and
    /// opened like any external file — the user can Save As to keep it. A
    /// same-path file that resolves locally is opened directly.
    func application(
        _ application: NSApplication,
        continue userActivity: NSUserActivity,
        restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void
    ) -> Bool {
        guard userActivity.activityType == MarkdownHandoffPayload.activityType else { return false }

        if userActivity.supportsContinuationStreams {
            let pending = pendingExternalOpenURLs
            userActivity.getContinuationStreams { inputStream, _, _ in
                guard let inputStream else { return }
                let box = HandoffStreamBox(stream: inputStream)
                DispatchQueue.global(qos: .userInitiated).async {
                    let data = MarkdownHandoffStream.receiveAll(from: box.stream)
                    guard let payload = MarkdownHandoffPayload.decode(data),
                          let url = AppDelegate.writeHandoffDocument(payload) else { return }
                    DispatchQueue.main.async {
                        pending.enqueue(url)
                        NotificationCenter.default.post(name: .openHiMarkdownFileURL, object: url)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
            return true
        }

        if let string = userActivity.userInfo?[MarkdownHandoffPayload.fileURLKey] as? String,
           let url = URL(string: string), MarkdownFileDropResolver.isSupportedFileURL(url) {
            pendingExternalOpenURLs.enqueue(url)
            NotificationCenter.default.post(name: .openHiMarkdownFileURL, object: url)
            return true
        }
        return false
    }

    /// Writes a handed-off document's content to a temporary file so it can open
    /// like any external file. Each handoff gets its own folder, so a second
    /// document with the same name never overwrites one still open (and edited)
    /// from an earlier handoff, and the name is reduced to one path component so
    /// a hostile `../` cannot leave that folder. Returns nil on a write failure.
    static func writeHandoffDocument(_ payload: MarkdownHandoffPayload) -> URL? {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("Handoff", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        var name = MarkdownFileNameSanitizer.component(payload.fileName)
        if name.isEmpty { name = "Handoff.md" }
        if (name as NSString).pathExtension.isEmpty { name += ".md" }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(name)
            try Data(payload.contents.utf8).write(to: url)
            return url
        } catch {
            return nil
        }
    }
}

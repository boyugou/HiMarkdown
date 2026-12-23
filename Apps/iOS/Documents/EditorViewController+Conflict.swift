import MarkdownCore
import PlatformKit
import UIKit

/// Two devices can change one document before a sync service brings them together.
/// The person decides what happens to the versions; nothing is thrown away before.
extension EditorViewController {
    func askAboutConflictIfNeeded() {
        guard isDocumentReady, document.documentState.contains(.inConflict), !hasPostponedConflict,
              presentedViewController == nil, viewIfLoaded?.window != nil else { return }
        let others = document.otherVersions()
        // Without a version that can be read there is nothing to choose from.
        guard let newest = others.first else { return }

        let alert = UIAlertController(
            title: NSLocalizedString("This document has two versions", comment: ""),
            message: Self.conflictMessage(newest, count: others.count),
            preferredStyle: .alert
        )
        func add(_ title: String, _ style: UIAlertAction.Style = .default, _ action: @escaping () throws -> Void) {
            alert.addAction(UIAlertAction(title: title, style: style) { [weak self] _ in
                do { try action() } catch { self?.presentConflictFailure(error) }
            })
        }
        add(NSLocalizedString("Keep Both", comment: "Keep both versions of a document")) { [weak self] in
            try self?.keepAllVersions(others)
        }
        alert.preferredAction = alert.actions.first
        add(NSLocalizedString("Keep Only This Version", comment: "")) { [weak self] in
            self?.document.forgetOtherVersions()
        }
        if others.count == 1 {
            add(NSLocalizedString("Keep Only the Other Version", comment: "")) { [weak self] in
                try self?.adopt(newest)
            }
        }
        add(NSLocalizedString("Decide Later", comment: ""), .cancel) { [weak self] in
            self?.hasPostponedConflict = true
        }
        present(alert, animated: true)
    }

    private static func conflictMessage(_ version: OtherDocumentVersion, count: Int) -> String {
        let when = version.date.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) }
        switch (version.device, when) {
        case let (device?, when?):
            return String(
                format: NSLocalizedString("It was also changed on \u{201C}%1$@\u{201D} on %2$@.", comment: ""),
                device,
                when
            )
        case let (nil, when?):
            return String(format: NSLocalizedString("It was also changed on another device on %@.", comment: ""), when)
        case let (device?, nil):
            return String(format: NSLocalizedString("It was also changed on \u{201C}%@\u{201D}.", comment: ""), device)
        case (nil, nil):
            return NSLocalizedString("It was also changed on another device.", comment: "")
        }
    }

    /// Writes each other version into a document of its own, beside this one when the
    /// app may write there and in My Files otherwise.
    func keepAllVersions(_ others: [OtherDocumentVersion]) throws {
        let store = MyFilesStore()
        let base = document.fileURL.deletingPathExtension().lastPathComponent
        var elsewhere: URL?
        for version in others {
            let device = version.device.map(MarkdownFileNameSanitizer.component) ?? ""
            let name = device.isEmpty ? base : "\(base) (\(device))"
            func write(into folder: URL) throws -> URL {
                let target = store.uniqueURL(forBaseName: name, extension: document.fileURL.pathExtension, in: folder)
                try store.write(version.contents, to: target)
                return target
            }
            do {
                _ = try write(into: document.fileURL.deletingLastPathComponent())
            } catch {
                elsewhere = try write(into: MyFilesStore.documentsRoot)
            }
        }
        document.forgetOtherVersions()
        guard let elsewhere else { return }
        let notice = UIAlertController(
            title: NSLocalizedString("Both versions were kept", comment: ""),
            message: String(
                format: NSLocalizedString("The other one is in My Files as \u{201C}%@\u{201D}.", comment: ""),
                elsewhere.lastPathComponent
            ),
            preferredStyle: .alert
        )
        notice.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(notice, animated: true)
    }

    /// Continues with the other version's text. Undo brings this one back.
    func adopt(_ version: OtherDocumentVersion) throws {
        guard let decoded = MarkdownFileEncoding.decode(version.contents) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        controller.commitPendingInput()
        let text = LineEnding.lf.normalizedTextForSaving(decoded.text)
        controller.apply(
            replacementRange: NSRange(location: 0, length: (controller.source as NSString).length),
            replacementString: text,
            selectedAfter: NSRange(location: 0, length: 0)
        )
        document.forgetOtherVersions()
    }

    private func presentConflictFailure(_ error: Error) {
        let alert = UIAlertController(
            title: NSLocalizedString("Couldn't settle the versions", comment: ""),
            message: error.localizedDescription,
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: NSLocalizedString("OK", comment: ""), style: .default))
        present(alert, animated: true)
    }
}

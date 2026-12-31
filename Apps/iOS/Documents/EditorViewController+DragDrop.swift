import PlatformKit
import UIKit
import UniformTypeIdentifiers

/// iPad/iPhone drag-and-drop INTO the editor text. A bare `UIDropInteraction`
/// (not `UITextDropDelegate`) handles the drop, because the built-in text-drop
/// model would turn a dropped image into an `NSTextAttachment` — a source-
/// fidelity violation, since `textStorage.string` must always equal the bytes on
/// disk, with no hook to redirect image drops to the sibling-file path. Three
/// content types are accepted, each routed to the exact path the rest of the
/// editor already uses:
///
/// - an image → `writeAndInsertImage(data:fileExtension:)`, writing the bytes
///   beside the document and inserting a relative `![](file)` reference (the
///   same as the photo-picker insertion), never an attachment;
/// - a web URL → `MarkdownEditorController.insertLink(title:destination:at:)`,
///   producing `[title](url)` at the drop point;
/// - plain text / `.md` content → `pasteSanitized(_:)`, the same invisible-
///   control-byte sanitizer the paste path runs.
///
/// The drop point is resolved to a source offset with `closestPosition(to:)`.
///
/// Required mitigation: a `UITextView` gets a `UITextDropDelegate` conformance
/// for free, whose built-in drop path would otherwise compete with this
/// interaction for the same drag session (a dropped image could land as BOTH a
/// text attachment via the built-in path and a sibling-file reference here).
/// `EditorTextDropSuppressor` is installed as the text view's `textDropDelegate`
/// and cancels every drop, leaving this interaction the sole handler.
extension EditorViewController: UIDropInteractionDelegate {
    /// Classification of a drop's payload, decided from the item providers before
    /// any bytes are loaded. Pure and `Equatable` so the routing decision is unit-
    /// testable without a `UIDropSession` (which UIKit does not let a test build).
    enum EditorDropContent: Equatable {
        case image
        case webURL
        case text
    }

    /// The type identifiers this drop accepts, in priority order: an image wins
    /// over a URL wins over plain text, so a drag that advertises several flavors
    /// (an image file also carries a file URL; a link also carries a title
    /// string) routes to the richest handler.
    static let acceptedDropImageType = UTType.image
    static let acceptedDropTextTypes = [
        "net.daringfireball.markdown",
        UTType.plainText.identifier,
        UTType.text.identifier
    ]

    /// Decides how a drop session's payload should be routed, from the type
    /// identifiers alone. Image beats URL beats text. Returns nil when nothing
    /// droppable is present.
    static func dropContent(
        hasImage: Bool,
        hasURL: Bool,
        hasText: Bool
    ) -> EditorDropContent? {
        if hasImage { return .image }
        if hasURL { return .webURL }
        if hasText { return .text }
        return nil
    }

    private func dropContent(for session: UIDropSession) -> EditorDropContent? {
        Self.dropContent(
            hasImage: session.hasItemsConforming(toTypeIdentifiers: [Self.acceptedDropImageType.identifier]),
            hasURL: session.canLoadObjects(ofClass: URL.self),
            hasText: session.hasItemsConforming(toTypeIdentifiers: Self.acceptedDropTextTypes)
        )
    }

    /// Installs the drop interaction on the editor's text view and suppresses the
    /// built-in text-drop path. Call once from `viewDidLoad`.
    func setUpEditorDropInteraction() {
        let textView = controller.textView
        textView.addInteraction(UIDropInteraction(delegate: self))
        // Suppress UITextView's free UITextDropDelegate path so it does not
        // double-handle the drop (see the type doc). The suppressor is retained
        // as an associated object because textDropDelegate is weak.
        let suppressor = EditorTextDropSuppressor()
        objc_setAssociatedObject(
            self,
            &EditorViewController.textDropSuppressorKey,
            suppressor,
            .OBJC_ASSOCIATION_RETAIN_NONATOMIC
        )
        textView.textDropDelegate = suppressor
    }

    private static var textDropSuppressorKey: UInt8 = 0

    // MARK: - UIDropInteractionDelegate

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool {
        dropContent(for: session) != nil
    }

    func dropInteraction(
        _ interaction: UIDropInteraction,
        sessionDidUpdate session: UIDropSession
    ) -> UIDropProposal {
        // Copy for external content; the editor never "moves" a drag out of
        // another view, so there is no local-move case to distinguish here.
        UIDropProposal(operation: dropContent(for: session) == nil ? .cancel : .copy)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession) {
        guard let content = dropContent(for: session) else { return }
        let location = resolvedDropLocation(session.location(in: controller.textView))
        switch content {
        case .image:
            loadDroppedImage(from: session, at: location)
        case .webURL:
            loadDroppedURL(from: session, at: location)
        case .text:
            loadDroppedText(from: session, at: location)
        }
    }

    // MARK: - Drop point

    /// Resolves a drop point (in the text view's coordinate space) to a source
    /// offset via `closestPosition(to:)`, so a drop lands where the user released
    /// it rather than always at the start or end. Falls back to the current caret
    /// when no position resolves (an empty document, a point outside any glyph).
    func resolvedDropLocation(_ point: CGPoint) -> Int {
        let textView = controller.textView
        guard let position = textView.closestPosition(to: point) else {
            return textView.selectedRange.location
        }
        return textView.offset(from: textView.beginningOfDocument, to: position)
    }

    // MARK: - Per-type loaders

    private func loadDroppedImage(from session: UIDropSession, at location: Int) {
        guard let provider = session.items.first?.itemProvider else { return }
        let typeID = Self.acceptedDropImageType.identifier
        guard provider.hasItemConformingToTypeIdentifier(typeID) else { return }
        provider.loadFileRepresentation(forTypeIdentifier: typeID) { [weak self] url, _ in
            // The temporary URL is valid only inside this callback; read the bytes
            // and choose an extension here, then hop to the main actor to write
            // beside the document and insert the reference.
            guard let url, let data = try? Data(regularFileAt: url) else { return }
            let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
            DispatchQueue.main.async {
                guard let self, self.canKeepOpen else { return }
                let target = self.controller.commitActiveCellEditor(preservingLocation: location)
                self.controller.textView.selectedRange = self.clampedCaret(target)
                self.writeAndInsertImage(data: data, fileExtension: ext)
            }
        }
    }

    private func loadDroppedURL(from session: UIDropSession, at location: Int) {
        _ = session.loadObjects(ofClass: URL.self) { [weak self] urls in
            // loadObjects delivers on the main queue.
            guard let self, self.canKeepOpen, let url = urls.first else { return }
            // A file URL that slipped past the image check is not a web link;
            // treat its text as pasted content instead of a broken `[..](file)`.
            guard !url.isFileURL else {
                self.controller.pasteSanitizedAtDropLocation(url.absoluteString, at: self.clampedCaret(location))
                return
            }
            let title = Self.linkTitle(for: url)
            let inserted = self.insertDroppedLink(title: title, destination: url.absoluteString, at: location)
            if !inserted {
                self.controller.pasteSanitizedAtDropLocation(url.absoluteString, at: self.clampedCaret(location))
            }
        }
    }

    private func loadDroppedText(from session: UIDropSession, at location: Int) {
        guard let provider = session.items.first?.itemProvider,
              provider.canLoadObject(ofClass: NSString.self) else { return }
        _ = provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
            // Convert to a value-type String before the main-queue hop so no
            // non-Sendable NSString is sent across the isolation boundary.
            guard let string = (object as? NSString) as String? else { return }
            DispatchQueue.main.async {
                guard let self, self.canKeepOpen else { return }
                self.controller.pasteSanitizedAtDropLocation(string, at: self.clampedCaret(location))
            }
        }
    }

    /// Sets the caret to the resolved drop location and inserts the link there,
    /// so the `[title](url)` lands where it was dropped. Split out from the async
    /// loader so the routing is unit-testable with a known location.
    @discardableResult
    func insertDroppedLink(title: String, destination: String, at location: Int) -> Bool {
        let target = controller.commitActiveCellEditor(preservingLocation: location)
        return controller.insertLink(title: title, destination: destination, at: clampedCaret(target).location)
    }

    private func clampedCaret(_ location: Int) -> NSRange {
        let length = (controller.textView.textStorage.string as NSString).length
        return NSRange(location: min(max(0, location), length), length: 0)
    }

    /// A human-readable link title from a dropped URL: the host (dropping a
    /// leading `www.`), falling back to the last path component, then the whole
    /// URL string — never empty, so the `[title](url)` label is always present.
    static func linkTitle(for url: URL) -> String {
        if let host = url.host, !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        // Older systems report no path for an address.
        if url.scheme?.lowercased() == "mailto" {
            let address = String(url.absoluteString.dropFirst("mailto:".count).prefix { $0 != "?" })
            if !address.isEmpty { return address.removingPercentEncoding ?? address }
        }
        let lastComponent = url.lastPathComponent
        if !lastComponent.isEmpty, lastComponent != "/" { return lastComponent }
        let string = url.absoluteString
        return string.isEmpty ? "link" : string
    }
}

/// A `UITextDropDelegate` that cancels every drop, installed on the editor's
/// text view so its built-in text-drop path never competes with the editor's
/// own `UIDropInteraction` (see `EditorViewController`'s drop extension). Being
/// the sole handler is what keeps a dropped image from becoming both a text
/// attachment (the built-in path) and a sibling-file reference (the real path).
final class EditorTextDropSuppressor: NSObject, UITextDropDelegate {
    func textDroppableView(
        _ textDroppableView: UIView & UITextDroppable,
        proposalForDrop drop: UITextDropRequest
    ) -> UITextDropProposal {
        UITextDropProposal(operation: .cancel)
    }
}

import EditorKit
import PlatformKit
import UIKit

/// The place to show once a document is open: a search result or a linked heading.
enum DocumentReveal: Equatable {
    case searchResult(String)
    case heading(String)
}

extension EditorViewController {
    func reveal(_ target: DocumentReveal?) {
        pendingReveal = target
        performPendingReveal()
    }

    /// Runs when the document is readable and on screen, whichever comes last.
    func performPendingReveal() {
        guard isDocumentReady, hasAppeared, let target = pendingReveal else { return }
        pendingReveal = nil
        let source = controller.source
        switch target {
        case .searchResult(let query):
            guard let match = MyFilesSearchEngine.match(query, in: source) else { return }
            let range = NSRange(match, in: source)
            controller.scrollToSourceLocation(range.location)
            controller.textView.flashSearchMatch(range)
        case .heading(let fragment):
            guard let location = MarkdownHeadingAnchor.headingLocation(forDestination: fragment, in: source)
            else { return }
            controller.scrollToSourceLocation(location)
        }
    }

    /// A linked note opens here when it exists where the link points. Any other
    /// file stays a link the person can edit.
    func canOpenLinkedDocument(_ url: URL) -> Bool {
        MarkdownFileTypes.isDocument(url) && FileManager.default.isReadableFile(atPath: url.path)
    }

    func openLinkedDocument(_ url: URL, heading: String?) {
        let target = heading.map(DocumentReveal.heading)
        (splitViewController as? WorkspaceSplitViewController)?.openDocument(url, revealing: target)
    }
}

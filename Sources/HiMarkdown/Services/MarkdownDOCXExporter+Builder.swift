import AppKit
import EditorKit
import Foundation
import MarkdownRender

extension MarkdownDOCXExporter {
    /// Walks a parsed document into the inner XML of `<w:body>` and collects the
    /// relationships and media parts the body references. One builder owns one
    /// `word/document.xml`; nested inline re-parses (emphasis, links) spawn a
    /// lightweight child builder sharing the parent's relationship/media sink.
    final class DocumentBuilder {
        let nsSource: NSString
        let spans: [MarkdownSpan]
        let blocks: [MarkdownBlock]
        let syntaxOptions: MarkdownSyntaxOptions
        /// Folder that relative image destinations resolve against — the
        /// document's directory. Nil (an unsaved document) leaves relative
        /// images on the alt-text fallback.
        let imageBaseURL: URL?
        /// Front-matter `root-url` base for `/`-rooted image paths, matching
        /// the editor renderer's resolution.
        let imageRootURL: URL?

        /// Relationship/media sinks live on the root builder; children forward to
        /// it so ids stay globally unique across the single `document.xml.rels`.
        private let root: DocumentBuilder?
        private var relationshipsStore: [Relationship] = []
        private var mediaStore: [MediaPart] = []
        private var nextRelationshipNumber = 1
        private var nextMediaNumber = 1
        private let definedFootnotes: Set<String>
        private var footnoteNumbers: MarkdownFootnoteNumbers
        /// Start number of each ordered-list run, in document order. OOXML
        /// numbering counters are document-global per (numId, ilvl), so every
        /// run needs its own `w:num` instance or a second list continues the
        /// first one's count. Instance i references numId `2 + i`.
        private var orderedListInstancesStore: [OrderedListInstance] = []
        /// Word bookmark names use ASCII identifiers, while Markdown fragments
        /// can contain Unicode and collision suffixes. Index the two once so
        /// every link and TOC entry can resolve before its heading is rendered.
        private var headingBookmarksByLocation: [Int: Int] = [:]
        private var headingBookmarksBySlug: [String: Int] = [:]

        var relationships: [Relationship] { (root ?? self).relationshipsStore }
        var media: [MediaPart] { (root ?? self).mediaStore }
        var orderedListInstances: [OrderedListInstance] { (root ?? self).orderedListInstancesStore }

        /// Registers a new ordered-list run and returns the numId its items use.
        func beginOrderedListInstance(start: Int, depth: Int, delimiter: unichar) -> Int {
            let owner = root ?? self
            owner.orderedListInstancesStore.append(OrderedListInstance(
                start: start,
                level: min(depth, 8),
                delimiter: delimiter
            ))
            return 1 + owner.orderedListInstancesStore.count
        }

        init(parsed: ParsedMarkdown, syntaxOptions: MarkdownSyntaxOptions, imageBaseURL: URL? = nil) {
            self.nsSource = parsed.source as NSString
            self.blocks = parsed.blocks.withoutLinesOfFencedCode()
                .sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.spans = parsed.spans.sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.syntaxOptions = syntaxOptions
            self.imageBaseURL = imageBaseURL
            self.imageRootURL = MarkdownImageRootURL.resolved(forSource: parsed.source, documentBaseURL: imageBaseURL)
            self.root = nil
            self.definedFootnotes = Set(blocks.compactMap { $0.footnoteLabel(in: parsed.source as NSString) })
            self.footnoteNumbers = MarkdownFootnoteNumbers(parsed)
            var assigned: Set<String> = []
            for block in blocks {
                guard case .heading = block.kind else { continue }
                let id = headingBookmarksByLocation.count + 1
                let slug = MarkdownHeadingSlug.uniqueAnchorSlug(
                    forHeadingText: substring(block.contentRange),
                    assigned: &assigned
                )
                headingBookmarksByLocation[block.sourceRange.location] = id
                headingBookmarksBySlug[slug] = id
            }
        }

        /// A child builder for an isolated inline substring. It re-parses spans
        /// but shares the parent's relationship/media/footnote state.
        init(
            inlineSource: String,
            spans: [MarkdownSpan],
            syntaxOptions: MarkdownSyntaxOptions,
            parent: DocumentBuilder
        ) {
            self.nsSource = inlineSource as NSString
            self.blocks = []
            self.spans = spans.sorted { $0.sourceRange.location < $1.sourceRange.location }
            self.syntaxOptions = syntaxOptions
            self.imageBaseURL = parent.imageBaseURL
            self.imageRootURL = parent.imageRootURL
            self.root = parent.root ?? parent
            self.definedFootnotes = []
            self.footnoteNumbers = MarkdownFootnoteNumbers()
        }

        func substring(_ range: NSRange) -> String {
            let location = max(0, range.location)
            let length = max(0, min(range.length, nsSource.length - location))
            guard location <= nsSource.length, length > 0 else { return "" }
            return nsSource.substring(with: NSRange(location: location, length: length))
        }

        func headingBookmark(at location: Int) -> Int? {
            headingBookmarksByLocation[location]
        }

        func headingBookmark(forDestination destination: String) -> Int? {
            guard destination.hasPrefix("#"), destination.count > 1 else { return nil }
            let fragment = String(destination.dropFirst())
            let slug = (fragment.removingPercentEncoding ?? fragment).lowercased()
            return (root ?? self).headingBookmarksBySlug[slug]
        }

        // MARK: - Relationship / media registration

        func addHyperlinkRelationship(target: String) -> String {
            let owner = root ?? self
            let id = "rIdLink\(owner.nextRelationshipNumber)"
            owner.nextRelationshipNumber += 1
            owner.relationshipsStore.append(Relationship(
                id: id,
                type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink",
                target: target,
                mode: "External"
            ))
            return id
        }

        /// Registers an image media part and its relationship, returning the
        /// relationship id and the part's pixel dimensions (or `nil` when the
        /// data is unusable).
        func addImageMedia(
            data: Data,
            fileExtension: String,
            contentType: String
        ) -> (relationshipID: String, size: CGSize, mediaNumber: Int)? {
            guard let image = NSImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
            let owner = root ?? self
            let number = owner.nextMediaNumber
            owner.nextMediaNumber += 1
            let path = "word/media/image\(number).\(fileExtension)"
            owner.mediaStore.append(MediaPart(path: path, data: data, contentType: contentType))
            let id = "rIdImage\(number)"
            owner.relationshipsStore.append(Relationship(
                id: id,
                type: "http://schemas.openxmlformats.org/officeDocument/2006/relationships/image",
                target: "media/image\(number).\(fileExtension)",
                mode: nil
            ))
            return (id, pixelSize(of: image), number)
        }

        // MARK: - Footnotes

        /// The number that a reference shows, nil for a label without a definition.
        func footnoteNumber(referredTo label: String) -> Int? {
            let owner = root ?? self
            return owner.definedFootnotes.contains(label) ? owner.footnoteNumbers.assign(label) : nil
        }

        /// The number of a note, nil if nothing refers to it.
        func footnoteNumber(of label: String) -> Int? { (root ?? self).footnoteNumbers[label] }

        // MARK: - Span window helpers

        func topLevelSpansContained(in range: NSRange) -> [MarkdownSpan] {
            let rangeEnd = NSMaxRange(range)
            // `spans` is location-sorted, so the spans starting inside `range`
            // form a contiguous window: binary-search its first index and walk
            // forward until a start passes `rangeEnd`, keeping this linear in the
            // block's span count rather than the whole document's, matching the
            // HTML and RTF emitters and keeping a span-dense export off the
            // O(blocks * spans) path a per-block full-span scan would take.
            var contained: [MarkdownSpan] = []
            var index = firstSpanIndex(withLocationAtLeast: range.location)
            while index < spans.count, spans[index].sourceRange.location < rangeEnd {
                let span = spans[index]
                if NSMaxRange(span.sourceRange) <= rangeEnd { contained.append(span) }
                index += 1
            }
            return topLevel(contained)
        }

        /// Index of the first span whose start location is `>= location`, via
        /// binary search over the location-sorted `spans`.
        private func firstSpanIndex(withLocationAtLeast location: Int) -> Int {
            var low = 0
            var high = spans.count
            while low < high {
                let mid = (low + high) / 2
                if spans[mid].sourceRange.location < location {
                    low = mid + 1
                } else {
                    high = mid
                }
            }
            return low
        }

        /// Spans not strictly contained in another, in location order — the
        /// outermost spans `renderInlineRuns` walks.
        private func topLevel(_ candidates: [MarkdownSpan]) -> [MarkdownSpan] {
            guard candidates.count > 1 else { return candidates }
            let sorted = candidates.sorted {
                let l = $0.sourceRange, r = $1.sourceRange
                if l.location != r.location { return l.location < r.location }
                return NSMaxRange(l) > NSMaxRange(r)
            }
            var result: [MarkdownSpan] = []
            var coveredEnd = Int.min
            for span in sorted where span.sourceRange.location >= coveredEnd {
                result.append(span)
                coveredEnd = NSMaxRange(span.sourceRange)
            }
            return result
        }
    }
}

private func pixelSize(of image: NSImage) -> CGSize {
    for representation in image.representations where representation.pixelsWide > 0 {
        return CGSize(width: representation.pixelsWide, height: representation.pixelsHigh)
    }
    return image.size
}

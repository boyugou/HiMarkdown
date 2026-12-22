#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// An attributed string for styling a long text in several passes.
///
/// `NSMutableAttributedString` keeps its runs in one array, so a run added in
/// the middle moves every later one, and the time to style a document grows
/// with the square of its length. This keeps the runs of each stretch of text
/// apart, so an addition moves only the runs near it.
///
/// An effective range can end at a segment boundary. The longest effective
/// ranges, and the enumerations that use them, do not.
final class SegmentedAttributes: NSMutableAttributedString {
    /// Long enough to make boundaries rare and short enough to move quickly.
    static let segmentLength = 8192

    private let segmentLength: Int
    private var source: NSString
    /// Attributes only: the text of a segment is a placeholder of its length.
    private var segments: [NSMutableAttributedString]

    init(_ source: String, segmentLength: Int = SegmentedAttributes.segmentLength) {
        self.source = source as NSString
        self.segmentLength = segmentLength
        segments = Self.segments(for: self.source.length, segmentLength: segmentLength)
        super.init()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    #if canImport(AppKit) && !targetEnvironment(macCatalyst)
    @available(*, unavailable)
    required init?(pasteboardPropertyList propertyList: Any, ofType type: NSPasteboard.PasteboardType) {
        fatalError("init(pasteboardPropertyList:ofType:) is not supported")
    }
    #endif

    private static func segments(for length: Int, segmentLength: Int) -> [NSMutableAttributedString] {
        let full = String(repeating: " ", count: min(length, segmentLength))
        return stride(from: 0, to: length, by: segmentLength).map { start in
            let count = min(segmentLength, length - start)
            return NSMutableAttributedString(
                string: count == segmentLength
                    ? full
                    : String(repeating: " ", count: count)
            )
        }
    }

    /// The text with all its attributes, as an ordinary attributed string.
    func joined() -> NSMutableAttributedString {
        let result = NSMutableAttributedString(string: source as String)
        // Core Foundation hands the attributes over as they are. The Swift
        // methods would convert each dictionary twice.
        var pending: (attributes: CFDictionary, range: CFRange)?
        func finish() {
            // Runs are set from front to back, so each one only splits the end.
            guard let pending, CFDictionaryGetCount(pending.attributes) > 0 else { return }
            CFAttributedStringSetAttributes(result, pending.range, pending.attributes, true)
        }
        for (number, segment) in segments.enumerated() {
            var index = 0
            while index < segment.length {
                var run = CFRange()
                guard let attributes = CFAttributedStringGetAttributes(segment, index, &run) else { break }
                index = run.location + run.length
                if let last = pending, CFEqual(last.attributes, attributes) {
                    pending?.range.length += run.length
                } else {
                    finish()
                    pending = (attributes, CFRange(location: number * segmentLength + run.location, length: run.length))
                }
            }
        }
        finish()
        return result
    }

    /// Gives every paragraph the style of its first character. TextKit does
    /// this to whatever it is given, one run at a time in the joined string.
    func unifyParagraphStyles() {
        var start = 0
        while start < length {
            var end = 0
            source.getParagraphStart(nil, end: &end, contentsEnd: nil, for: NSRange(location: start, length: 0))
            let paragraph = NSRange(location: start, length: end - start)
            var run = NSRange()
            if let style = attribute(.paragraphStyle, at: start, longestEffectiveRange: &run, in: paragraph),
               run != paragraph {
                addAttribute(.paragraphStyle, value: style, range: paragraph)
            }
            start = end
        }
    }

    // MARK: - Reading

    override var string: String { source as String }
    override var length: Int { source.length }

    override func attributes(at location: Int, effectiveRange range: NSRangePointer?) -> [NSAttributedString.Key: Any] {
        let segment = location / segmentLength, start = segment * segmentLength
        let attributes = segments[segment].attributes(at: location - start, effectiveRange: range)
        range?.pointee.location += start
        return attributes
    }

    override func attribute(
        _ name: NSAttributedString.Key, at location: Int, effectiveRange range: NSRangePointer?
    ) -> Any? {
        let segment = location / segmentLength, start = segment * segmentLength
        let value = segments[segment].attribute(name, at: location - start, effectiveRange: range)
        range?.pointee.location += start
        return value
    }

    override func attributes(
        at location: Int, longestEffectiveRange range: NSRangePointer?, in limit: NSRange
    ) -> [NSAttributedString.Key: Any] {
        guard let range else { return attributes(at: location, effectiveRange: nil) }
        let attributes = attributes(at: location, effectiveRange: nil) as NSDictionary
        range.pointee = longestRange(at: location, in: limit) { segment, offset, limit, run in
            let found = segment.attributes(at: offset, longestEffectiveRange: &run, in: limit) as NSDictionary
            return found.isEqual(attributes)
        }
        return attributes as? [NSAttributedString.Key: Any] ?? [:]
    }

    override func attribute(
        _ name: NSAttributedString.Key, at location: Int, longestEffectiveRange range: NSRangePointer?,
        in limit: NSRange
    ) -> Any? {
        let value = attribute(name, at: location, effectiveRange: nil)
        guard let range else { return value }
        range.pointee = longestRange(at: location, in: limit) { segment, offset, limit, run in
            let found = segment.attribute(name, at: offset, longestEffectiveRange: &run, in: limit)
            // A value can be of a Swift class that is not an `NSObject`.
            switch (value, found) {
            case (nil, nil): return true
            case let (value?, found?): return CFEqual(value as AnyObject, found as AnyObject)
            default: return false
            }
        }
        return value
    }

    /// Joins the runs of neighboring segments while `matches` says that the
    /// attributes at an offset are the wanted ones.
    private func longestRange(
        at location: Int,
        in limit: NSRange,
        matches: (_ segment: NSMutableAttributedString, _ offset: Int, _ limit: NSRange, _ run: inout NSRange) -> Bool
    ) -> NSRange {
        func run(at position: Int) -> NSRange? {
            let segment = position / segmentLength, start = segment * segmentLength
            let bounds = NSIntersectionRange(limit, NSRange(location: start, length: segments[segment].length))
            var run = NSRange()
            guard matches(
                segments[segment], position - start, NSRange(location: bounds.location - start, length: bounds.length),
                &run
            ) else { return nil }
            return NSRange(location: run.location + start, length: run.length)
        }
        guard var result = run(at: location) else { return NSRange(location: location, length: 1) }
        while result.location > limit.location, result.location % segmentLength == 0,
              let previous = run(at: result.location - 1) {
            result = NSUnionRange(previous, result)
        }
        while NSMaxRange(result) < NSMaxRange(limit), NSMaxRange(result) % segmentLength == 0,
              let next = run(at: NSMaxRange(result)) {
            result = NSUnionRange(result, next)
        }
        return result
    }

    // MARK: - Changing attributes

    private func forEachSegment(in range: NSRange, _ body: (NSMutableAttributedString, NSRange) -> Void) {
        var position = range.location
        let end = NSMaxRange(range)
        while position < end {
            let segment = position / segmentLength, start = segment * segmentLength
            let count = min(end, start + segmentLength) - position
            body(segments[segment], NSRange(location: position - start, length: count))
            position += count
        }
    }

    override func setAttributes(_ attributes: [NSAttributedString.Key: Any]?, range: NSRange) {
        forEachSegment(in: range) { $0.setAttributes(attributes, range: $1) }
    }

    override func addAttribute(_ name: NSAttributedString.Key, value: Any, range: NSRange) {
        forEachSegment(in: range) { $0.addAttribute(name, value: value, range: $1) }
    }

    override func addAttributes(_ attributes: [NSAttributedString.Key: Any] = [:], range: NSRange) {
        forEachSegment(in: range) { $0.addAttributes(attributes, range: $1) }
    }

    override func removeAttribute(_ name: NSAttributedString.Key, range: NSRange) {
        forEachSegment(in: range) { $0.removeAttribute(name, range: $1) }
    }

    /// Styling never changes the text. This keeps the class correct for
    /// callers that do.
    override func replaceCharacters(in range: NSRange, with string: String) {
        let whole = joined()
        whole.replaceCharacters(in: range, with: string)
        source = whole.mutableString.copy() as? NSString ?? NSString()
        segments = Self.segments(for: source.length, segmentLength: segmentLength)
        whole.enumerateAttributes(in: NSRange(location: 0, length: whole.length)) { attributes, range, _ in
            setAttributes(attributes, range: range)
        }
    }
}

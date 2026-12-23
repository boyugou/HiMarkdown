import AppKit
import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// A picture that cannot be shown says so on the page.
@MainActor
final class MissingPictureTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = try makeMarkdownTextViewTemporaryDirectory()
        try Data("not a picture".utf8).write(to: folder.appendingPathComponent("notes.png"))
        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
            .write(to: folder.appendingPathComponent("lake.png"))
    }

    override func tearDown() async throws {
        try FileManager.default.removeItem(at: folder)
    }

    private func render(
        _ source: String, caret: Int? = nil, saved: Bool = true, remote: ((String) -> RemotePicture)? = nil
    ) -> NSAttributedString {
        var renderer = MarkdownAttributeRenderer(remoteImageProvider: remote)
        renderer.missingPictureText = \.message
        return renderer.render(
            source, width: 600, activeRanges: caret.map { [NSRange(location: $0, length: 0)] } ?? [],
            imageBaseURL: saved ? folder : nil
        )
    }

    private func panel(in text: NSAttributedString) -> MarkdownImagePreview? {
        var found: MarkdownImagePreview?
        text.enumerateAttribute(.hiMarkdownImagePreview, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            found = found ?? value as? MarkdownImagePreview
        }
        return found
    }

    private func missing(in text: NSAttributedString) -> MissingPicture? {
        text.missingPicture(in: NSRange(location: 0, length: text.length))
    }

    func testAPictureOnItsOwnLineSaysWhyItIsMissing() throws {
        let web = "https://example.org/a%20b/lake.png?size=2"
        let cases: [(source: String, saved: Bool, remote: ((String) -> RemotePicture)?, MissingPictureReason, String)] =
            [
                (
                    "![The lake](pictures/lake%20one.png)",
                    true,
                    nil,
                    .notFound(path: "pictures/lake one.png"),
                    "The lake"
                ),
                ("![](pictures/lake%20one.png)", true, nil, .notFound(path: "pictures/lake one.png"), "lake one.png"),
                ("![A **bold** note](notes.png)", true, nil, .notAPicture, "A bold note"),
                ("![The lake](lake.png)", false, nil, .needsSavedDocument, "The lake"),
                ("![The lake]()", true, nil, .noAddress, "The lake"),
                ("![](\(web))", true, nil, .remotePicturesOff, "lake.png"),
                ("![](\(web))", true, { _ in .loading }, .loading, "lake.png"),
                ("![](\(web))", true, { _ in .failed }, .notLoaded(host: "example.org"), "lake.png"),
                ("<img src=\"gone.png\" alt=\"The lake\">", true, nil, .notFound(path: "gone.png"), "The lake"),
            ]
        for (source, saved, remote, reason, title) in cases {
            let text = render(source + "\n", saved: saved, remote: remote)
            let missing = try XCTUnwrap(panel(in: text)?.missingPicture, source)
            XCTAssertEqual(missing.reason, reason, source)
            XCTAssertEqual(missing.title, title, source)
            XCTAssertEqual(missing.detail == nil, reason == .loading, source)
            XCTAssertEqual(text.string, source + "\n")
        }
        XCTAssertNotNil(panel(in: render("![The lake](lake.png)\n"))?.image)
    }

    func testThePanelKeepsItsHeightWhenTheReasonIsKnown() throws {
        let source = "![](https://example.org/lake.png)\n"
        let loading = try XCTUnwrap(panel(in: render(source, remote: { _ in .loading })))
        let failed = try XCTUnwrap(panel(in: render(source, remote: { _ in .failed })))
        XCTAssertEqual(loading.bounds, failed.bounds)
        XCTAssertEqual(loading.bounds.width, 600)
    }

    func testAPictureInASentenceBecomesALabel() throws {
        let source = "Before ![the lake](gone.png) and ![](notes.png) after.\n"
        let text = render(source)
        XCTAssertNil(panel(in: text))
        let missing = try XCTUnwrap(missing(in: text))
        XCTAssertEqual(missing.title, "the lake")
        XCTAssertEqual(missing.reason, .notFound(path: "gone.png"))
        let second = (source as NSString).range(of: "![](notes.png)")
        XCTAssertEqual(text.missingPicture(in: second)?.reason, .notAPicture)
        // The line is no higher than one without a picture.
        XCTAssertLessThan(missing.size(fitting: 600).height, 24)
    }

    func testTheCaretShowsTheSourceInTheColorOfTheText() throws {
        for source in ["![The lake](gone.png)\n", "Before ![the lake](gone.png) after.\n"] {
            let place = (source as NSString).range(of: "lake").location
            let text = render(source, caret: place)
            XCTAssertNil(panel(in: text), source)
            XCTAssertNil(missing(in: text), source)
            let attributes = text.attributes(at: place, effectiveRange: nil)
            XCTAssertNil(attributes[.backgroundColor], source)
            XCTAssertEqual(attributes[.foregroundColor] as? NSColor, ThemePalette(theme: .system).color(.text), source)
        }
    }

    func testThePanelStandsInTheColumnOfItsListItem() throws {
        let alone = try XCTUnwrap(panel(in: render("![The lake](gone.png)\n")))
        let nested = try XCTUnwrap(panel(in: render("- An item:\n\n  ![The lake](gone.png)\n")))
        XCTAssertEqual(alone.bounds.width, 600)
        XCTAssertLessThan(nested.bounds.width, 580)
        XCTAssertEqual(nested.bounds.height, alone.bounds.height)
    }

    func testTheTextOfALabelStandsInItsMiddle() throws {
        let missing = try XCTUnwrap(missing(in: render("Before ![HHHH](gone.png) after.\n")))
        XCTAssertNotNil(missing.detail)
        let size = missing.size(fitting: 600)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
            bitsPerPixel: 0
        ))
        let context = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        context.cgContext.translateBy(x: 0, y: size.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        missing.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let letters = Int(size.width * 0.6)..<Int(size.width - 6)
        let rows = (0..<Int(size.height)).filter { y in
            letters.contains { x in (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.4 }
        }
        let middle = try CGFloat(XCTUnwrap(rows.first) + XCTUnwrap(rows.last) + 1) / 2
        XCTAssertEqual(middle, size.height / 2, accuracy: 2, "\(rows) of \(size.height)")
    }

    func testAPictureThatArrivesTakesThePlaceOfThePanel() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = "Above.\n\n![The lake](new.png)\n\nBelow."
        host.container.documentURL = folder.appendingPathComponent("Note.md")
        host.container.renderer.localImageLoader = { url, cache in cache.load(at: url) }
        host.container.updateText(source)
        host.container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let storage = try XCTUnwrap(host.container.textView.textStorage)
        XCTAssertEqual(panel(in: storage)?.missingPicture?.reason, .notFound(path: "new.png"))

        try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
            .write(to: folder.appendingPathComponent("new.png"))
        host.container.refreshRenderedPreviews()
        host.container.applyMarkdownRendering(preservingSelection: true)
        XCTAssertNotNil(panel(in: storage)?.image)
        XCTAssertNil(missing(in: storage))
        XCTAssertEqual(storage.string, source)
    }

    func testAPartOfThePageLooksLikeTheWholePage() {
        let source = """
        Above ![a label](gone.png) in a line.

        ![The lake](gone.png "A title")

        - An item:

          ![](notes.png)

        > ![Quoted](gone.png)

        Below.
        """
        let renderer = MarkdownAttributeRenderer()
        let document = renderer.parse(source)
        let full = renderer.render(document: document, width: 600, imageBaseURL: folder)
        let text = source as NSString
        var location = 0
        while location < text.length {
            let window = text.lineRange(for: NSRange(location: location, length: 0))
            let part = renderer.render(document: document, width: 600, imageBaseURL: folder, restrictedTo: window)
            let difference = RenderFingerprint.firstDivergence(
                part.attributedSubstring(from: window), full.attributedSubstring(from: window)
            )
            XCTAssertNil(difference, text.substring(with: window))
            location = NSMaxRange(window)
        }
    }

    func testVoiceOverSaysWhyAPictureIsMissing() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let source = "Above.\n\n![The lake](gone.png)\n\nSee ![](gone.png) too."
        host.container.documentURL = folder.appendingPathComponent("Note.md")
        host.container.renderer.localImageLoader = { url, cache in cache.load(at: url) }
        host.container.updateText(source)
        host.container.textView.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let spoken = host.container.textView
            .accessibilityAttributedString(for: NSRange(location: 0, length: source.utf16.count))
        let reason = String(format: L("Not found: %@"), "gone.png")
        XCTAssertEqual(spoken?.string, "Above.\n\nThe lake, \(reason)\n\nSee gone.png, \(reason) too.")
    }

    func testAClickOnThePanelLeadsToTheEndOfTheAddress() throws {
        for source in [
            "Above.\n\n![The lake](gone.png \"400x\")\n\nBelow.", "Above.\n\n![](gone.png)\n\nBelow.",
            "Above.\n\n<img src=\"gone.png\" alt=\"The lake\">\n\nBelow.",
            "Above.\n\n<img alt=\"gone.png\" src='gone.png'>\n\nBelow.",
        ] {
            let host = makeMarkdownTextViewFocusedEditor()
            let view = host.container.textView
            host.container.documentURL = folder.appendingPathComponent("Note.md")
            host.container.renderer.localImageLoader = { url, cache in cache.load(at: url) }
            host.container.updateText(source)
            view.setSelectedRange(NSRange(location: 0, length: 0))
            host.container.applyMarkdownRendering(preservingSelection: true)
            let place = try XCTUnwrap(panelFrame(in: view), source)
            let address = NSMaxRange((source as NSString).range(of: "gone.png", options: .backwards))
            XCTAssertFalse(view.handleMissingPictureClick(at: NSPoint(x: place.midX, y: place.minY - 6)), source)
            XCTAssertTrue(view.handleMissingPictureClick(at: NSPoint(x: place.midX, y: place.midY)), source)
            XCTAssertEqual(view.selectedRange(), NSRange(location: address, length: 0), source)
            host.container.applyMarkdownRendering(preservingSelection: true)
            XCTAssertNil(view.textStorage?.missingPicture(in: NSRange(location: 0, length: source.utf16.count)), source)
        }
    }

    func testAClickOnThePanelOpensTheFolderThatNeedsAccess() throws {
        let host = makeMarkdownTextViewFocusedEditor()
        let view = host.container.textView
        host.container.documentURL = folder.appendingPathComponent("Note.md")
        host.container.renderer.localImageLoader = { _, _ in .permissionDenied }
        var opened: URL?
        host.container.localImages.openFolder = { opened = $0 }
        host.container.updateText("Above.\n\n![The lake](pictures/lake.png)\n\nBelow.")
        view.setSelectedRange(NSRange(location: 0, length: 0))
        host.container.applyMarkdownRendering(preservingSelection: true)
        let place = try XCTUnwrap(panelFrame(in: view))
        XCTAssertTrue(view.handleMissingPictureClick(at: NSPoint(x: place.midX, y: place.midY)))
        XCTAssertEqual(opened?.lastPathComponent, "pictures")
        XCTAssertEqual(view.selectedRange().location, 0)
    }

    private func panelFrame(in view: MarkdownTextView) throws -> NSRect? {
        try XCTUnwrap(view.layoutManager).ensureLayout(for: try XCTUnwrap(view.textContainer))
        var frame: NSRect?
        view.textStorage?.enumerateAttribute(
            .hiMarkdownImagePreview, in: NSRange(location: 0, length: view.string.utf16.count)
        ) { value, range, _ in
            if let preview = value as? MarkdownImagePreview {
                frame = view.imagePreviewDrawRect(preview, carrierRange: range)
            }
        }
        return frame
    }

    func testAPictureThatCouldNotBeLoadedIsReportedOnceAndAskedForAgainLater() async throws {
        let png = try makeMarkdownTextViewPNGImage(size: NSSize(width: 24, height: 16))
        StubbedPictures.answers = [nil, png]
        let loader = MarkdownRemoteImageLoader(
            retryInterval: .milliseconds(1), protocolClasses: [StubbedPictures.self]
        )
        let observer = Observer()
        loader.addImageObserver(observer)
        let address = "https://example.org/lake.png"

        guard case .loading = loader.picture(for: address) else { return XCTFail("the first answer") }
        await observer.wait(for: 1)
        try await Task.sleep(for: .milliseconds(5))
        guard case .failed = loader.picture(for: address) else { return XCTFail("after the failure") }
        await observer.wait(for: 2)
        guard case .image = loader.picture(for: address) else { return XCTFail("after the second request") }
    }

    func testAnAddressThatIsNotOfTheWebIsNeverLoaded() {
        let loader = MarkdownRemoteImageLoader(protocolClasses: [StubbedPictures.self])
        for address in ["data:image/png;base64,AAAA", "file:///tmp/x.png"] {
            guard case .failed = loader.picture(for: address) else { return XCTFail(address) }
        }
    }
}

private final class Observer: AsyncRenderedImageObserver {
    private(set) var count = 0

    func asyncRenderedImageDidBecomeAvailable() { count += 1 }

    @MainActor
    func wait(for expected: Int) async {
        for _ in 0..<500 where count < expected { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(count, expected)
    }
}

/// Answers requests in place of the network. Nil is an error of the server.
private final class StubbedPictures: URLProtocol {
    nonisolated(unsafe) static var answers: [Data?] = []

    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let answer = Self.answers.isEmpty ? nil : Self.answers.removeFirst()
        guard let url = request.url, let response = HTTPURLResponse(
            url: url, statusCode: answer == nil ? 500 : 200, httpVersion: nil, headerFields: nil
        ) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let answer { client?.urlProtocol(self, didLoad: answer) }
        client?.urlProtocolDidFinishLoading(self)
    }
}

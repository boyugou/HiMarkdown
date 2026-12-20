import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

final class MarkdownImageRootURLTests: XCTestCase {
    // MARK: - Front-matter value extraction

    func testReadsRootUrlFromFrontMatter() {
        let source = "---\ntitle: Hi\nroot-url: /srv/site\n---\n\n# Body"
        XCTAssertEqual(MarkdownImageRootURL.frontMatterValue(forKey: "root-url", in: source), "/srv/site")
    }

    func testStripsQuotesFromFrontMatterValue() {
        XCTAssertEqual(
            MarkdownImageRootURL.frontMatterValue(forKey: "root-url", in: "---\nroot-url: \"/a b/site\"\n---\n"),
            "/a b/site"
        )
        XCTAssertEqual(
            MarkdownImageRootURL.frontMatterValue(forKey: "root-url", in: "---\nroot-url: 'rel/path'\n---\n"),
            "rel/path"
        )
    }

    func testIgnoresRootUrlOutsideFrontMatter() {
        // A `root-url:` line in the body (after the closing delimiter) is not metadata.
        let source = "---\ntitle: Hi\n---\n\nroot-url: /not/metadata\n"
        XCTAssertNil(MarkdownImageRootURL.frontMatterValue(forKey: "root-url", in: source))
    }

    func testNoFrontMatterYieldsNil() {
        XCTAssertNil(MarkdownImageRootURL.frontMatterValue(forKey: "root-url", in: "# Just a heading\nroot-url: /x\n"))
    }

    // MARK: - Root directory resolution

    func testAbsoluteRootResolvesAsFileURL() {
        let root = MarkdownImageRootURL.resolved(
            forSource: "---\nroot-url: /srv/site\n---\n",
            documentBaseURL: URL(fileURLWithPath: "/docs", isDirectory: true)
        )
        XCTAssertEqual(root?.path, "/srv/site")
    }

    func testRelativeRootResolvesAgainstDocumentDirectory() {
        let root = MarkdownImageRootURL.resolved(
            forSource: "---\nroot-url: assets\n---\n",
            documentBaseURL: URL(fileURLWithPath: "/docs/sub", isDirectory: true)
        )
        XCTAssertEqual(root?.path, "/docs/sub/assets")
    }

    func testNoRootUrlYieldsNilRoot() {
        XCTAssertNil(MarkdownImageRootURL.resolved(
            forSource: "# No front matter",
            documentBaseURL: URL(fileURLWithPath: "/docs", isDirectory: true)
        ))
    }

    // MARK: - Rooted-destination resolution

    func testRootedDestinationResolvesBelowRoot() {
        let root = URL(fileURLWithPath: "/srv/site", isDirectory: true)
        XCTAssertEqual(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/blog/img/x.png", rootURL: root)?.path,
            "/srv/site/blog/img/x.png"
        )
    }

    func testNonRootedDestinationOrNoRootYieldsNil() {
        let root = URL(fileURLWithPath: "/srv/site", isDirectory: true)
        XCTAssertNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "img/x.png", rootURL: root),
            "relative path is not the root's job"
        )
        XCTAssertNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/img/x.png", rootURL: nil),
            "no root configured"
        )
    }

    func testRootedDestinationCannotEscapeRootViaDotDot() {
        let root = URL(fileURLWithPath: "/srv/site", isDirectory: true)
        XCTAssertNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/../secret.png", rootURL: root),
            "a .. segment must not escape the confinement root"
        )
        XCTAssertNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/blog/../../secret.png", rootURL: root),
            "nested traversal must not escape the root"
        )
        // In-root `..` normalization is fine — it stays under the root.
        XCTAssertEqual(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/blog/../img/x.png", rootURL: root)?.path,
            "/srv/site/img/x.png"
        )
    }

    func testRootedDestinationCannotEscapeRootViaSymlink() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("root-\(UUID().uuidString)", isDirectory: true)
        let outside = fm.temporaryDirectory.appendingPathComponent("outside-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root); try? fm.removeItem(at: outside) }

        // A symlink inside the root that points OUTSIDE it must be rejected,
        // even though its lexical path sits under the root.
        let secret = outside.appendingPathComponent("secret.png")
        try Data("x".utf8).write(to: secret)
        try fm.createSymbolicLink(at: root.appendingPathComponent("escape.png"), withDestinationURL: secret)
        XCTAssertNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/escape.png", rootURL: root),
            "a symlink escaping the root must be rejected"
        )

        // A symlink that stays within the root still resolves.
        let inner = root.appendingPathComponent("inner.png")
        try Data("y".utf8).write(to: inner)
        try fm.createSymbolicLink(at: root.appendingPathComponent("ok.png"), withDestinationURL: inner)
        XCTAssertNotNil(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/ok.png", rootURL: root),
            "a symlink staying within the root resolves"
        )
    }

    func testFilesystemRootConfigResolvesRootedDestinations() {
        // root-url: / means the filesystem root — a degenerate but valid config
        // where the boundary is just "/", so /img.png resolves to /img.png.
        let root = URL(fileURLWithPath: "/", isDirectory: true)
        XCTAssertEqual(
            MarkdownImageRootURL.imageURL(forRootedDestination: "/img.png", rootURL: root)?.path,
            "/img.png"
        )
    }

    // MARK: - Local image resolver (file: host filtering)

    func testRemoteHostFileURLImageIsRejected() {
        XCTAssertNil(
            MarkdownLocalImageResolver.resolve(destination: "file://evil.example.com/share/x.png", imageBaseURL: nil),
            "a remote-host file: image would read from a network mount"
        )
        // A local file: URL (empty host) still resolves.
        XCTAssertEqual(
            MarkdownLocalImageResolver.resolve(destination: "file:///srv/site/x.png", imageBaseURL: nil)?.path,
            "/srv/site/x.png"
        )
    }

    // MARK: - Renderer integration

    func testLocalImageURLUsesRootForAbsolutePathsWhenSet() {
        var renderer = MarkdownAttributeRenderer()
        let base = URL(fileURLWithPath: "/docs", isDirectory: true)
        renderer.imageRootURL = URL(fileURLWithPath: "/srv/site", isDirectory: true)
        XCTAssertEqual(
            renderer.localImageURL(destination: "/img/x.png", imageBaseURL: base)?.path,
            "/srv/site/img/x.png"
        )
    }

    func testLocalImageURLKeepsFilesystemRootWhenNoRootSet() {
        let renderer = MarkdownAttributeRenderer()
        let base = URL(fileURLWithPath: "/docs", isDirectory: true)
        XCTAssertEqual(renderer.localImageURL(destination: "/img/x.png", imageBaseURL: base)?.path, "/img/x.png")
    }
}

import XCTest
@testable import HiMarkdown
@testable import MarkdownRender

/// The vendored JS bundles load through `SwiftPMResourceBundle` probing, never
/// `Bundle.module`. SwiftPM emits each resource bundle as a standard macOS
/// bundle (`Contents/Info.plist` + `Contents/Resources/...`); a locator that
/// assumes any other layout silently disables math and diagrams while every
/// other test keeps passing.
final class SwiftPMResourceBundleTests: XCTestCase {
    private var scratchDirectory: URL!

    override func setUpWithError() throws {
        scratchDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftPMResourceBundleTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratchDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: scratchDirectory)
    }

    func testMathJaxBundleResolvesFromTheMarkdownRenderBundle() throws {
        let url = try XCTUnwrap(
            MarkdownRenderResource.url("mathjax-svg.bundle", withExtension: "js"),
            "mathjax-svg.bundle.js was not found; math rendering is silently disabled"
        )
        XCTAssertGreaterThan(try Data(contentsOf: url).count, 1_000_000)
    }

    func testMermaidBundleResolvesFromTheExecutableBundle() throws {
        let url = try XCTUnwrap(
            VendoredResource.url("mermaid.bundle", withExtension: "js"),
            "mermaid.bundle.js was not found; diagrams are silently disabled"
        )
        XCTAssertGreaterThan(try Data(contentsOf: url).count, 100_000)
    }

    func testLocalizationTablesResolveFromTheExecutableBundle() throws {
        let bundle = try XCTUnwrap(VendoredResource.resourceBundle())
        XCTAssertNotNil(
            bundle.url(forResource: "Localizable", withExtension: "strings", subdirectory: nil, localization: "de")
        )
    }

    func testLocatorLoadsABundleWithTheStandardMacOSLayout() throws {
        try makeBundle(named: "Sample.bundle", in: scratchDirectory, resource: "payload.txt")

        let bundle = try XCTUnwrap(SwiftPMResourceBundle.locate("Sample.bundle", in: [scratchDirectory]))

        XCTAssertNotNil(bundle.url(forResource: "payload", withExtension: "txt"))
    }

    func testLocatorFallsThroughRootsThatDoNotHoldTheBundle() throws {
        let emptyRoot = scratchDirectory.appendingPathComponent("empty", isDirectory: true)
        let populatedRoot = scratchDirectory.appendingPathComponent("populated", isDirectory: true)
        try FileManager.default.createDirectory(at: emptyRoot, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: populatedRoot, withIntermediateDirectories: true)
        try makeBundle(named: "Sample.bundle", in: populatedRoot, resource: "payload.txt")

        let bundle = try XCTUnwrap(SwiftPMResourceBundle.locate("Sample.bundle", in: [emptyRoot, populatedRoot]))

        XCTAssertNotNil(bundle.url(forResource: "payload", withExtension: "txt"))
    }

    func testLocatorReturnsNilWhenNoRootHoldsTheBundle() {
        XCTAssertNil(SwiftPMResourceBundle.locate("Missing.bundle", in: [scratchDirectory]))
    }

    private func makeBundle(named name: String, in root: URL, resource: String) throws {
        let contents = root.appendingPathComponent(name, isDirectory: true)
            .appendingPathComponent("Contents", isDirectory: true)
        let resources = contents.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "CFBundleIdentifier": "test.\(name)",
            "CFBundlePackageType": "BNDL",
        ]
        try (plist as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
        try "payload".write(to: resources.appendingPathComponent(resource), atomically: true, encoding: .utf8)
    }
}

// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "HiMarkdown",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15),
        // iOS/iPadOS 18+ for the shared library targets (MarkdownCore,
        // MarkdownRender, EditorKit, MarkdownExport, PlatformKit) and the iOS app
        // (Apps/iOS), whose editor draws the shared renderer's overlay over a
        // TextKit 1 UITextView. The HiMarkdown executable is macOS-only (AppKit)
        // and is not built for the iOS destination.
        .iOS(.v18)
    ],
    products: [
        .executable(name: "HiMarkdown", targets: ["HiMarkdown"]),
        // The platform-agnostic Markdown engine (parser + value types), shared by
        // the macOS executable and the iOS/iPadOS app (Apps/iOS). Pure Foundation,
        // Sendable, no AppKit/SwiftUI/WebKit/JavaScriptCore.
        .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
        // Cross-platform Color/Font/Image/BezierPath aliases (AppKit on macOS,
        // UIKit on iOS/iPadOS) so the shared renderer can be written once.
        .library(name: "PlatformKit", targets: ["PlatformKit"]),
        .library(name: "MarkdownRender", targets: ["MarkdownRender"]),
        // Platform-agnostic editing engine: pure edit-plan computers (typing,
        // paired delimiters, list/table/line edits, smart punctuation) operating
        // on String/NSRange, shared by the macOS executable and the iOS app.
        .library(name: "EditorKit", targets: ["EditorKit"]),
        // Foundation-only export emitters (HTML document/body, math pre-render,
        // image inlining, XML text sanitation), shared by the macOS app's
        // export commands and the iOS app's share-as-HTML/PDF.
        .library(name: "MarkdownExport", targets: ["MarkdownExport"])
    ],
    targets: [
        .target(
            name: "MarkdownCore",
            path: "Sources/MarkdownCore"
        ),
        .target(
            name: "PlatformKit",
            path: "Sources/PlatformKit"
        ),
        .target(
            name: "MarkdownRender",
            dependencies: ["MarkdownCore", "PlatformKit"],
            path: "Sources/MarkdownRender",
            resources: [.copy("Resources/mathjax-svg.bundle.js")]
        ),
        .target(
            name: "EditorKit",
            dependencies: ["MarkdownCore", "PlatformKit", "MarkdownRender"],
            path: "Sources/EditorKit"
        ),
        .target(
            name: "MarkdownExport",
            dependencies: ["MarkdownCore", "PlatformKit", "MarkdownRender", "EditorKit"],
            path: "Sources/MarkdownExport"
        ),
        .executableTarget(
            name: "HiMarkdown",
            dependencies: ["MarkdownCore", "PlatformKit", "MarkdownRender", "EditorKit", "MarkdownExport"],
            path: "Sources/HiMarkdown",
            resources: [
                // Mermaid IIFE bundle loaded into an offscreen WKWebView for
                // in-editor diagram rendering (no CDN at runtime, sandbox-
                // safe). Rebuilt by script/build_mermaid_bundle.sh.
                .copy("Resources/mermaid.bundle.js"),
                // Full license texts for the bundled MathJax/Mermaid JS,
                // shown by the Acknowledgements window (Help menu).
                .copy("Resources/Acknowledgements.txt"),
            ]
        ),
        .testTarget(
            name: "MarkdownCoreTests",
            dependencies: ["MarkdownCore"],
            path: "Tests/MarkdownCoreTests"
        ),
        .testTarget(
            name: "PlatformKitTests",
            dependencies: ["PlatformKit"],
            path: "Tests/PlatformKitTests"
        ),
        .target(name: "TestEnvironment", path: "Tests/TestEnvironment"),
        .testTarget(
            name: "HiMarkdownTests",
            dependencies: [
                "HiMarkdown", "MarkdownCore", "MarkdownRender", "EditorKit", "MarkdownExport", "TestEnvironment"
            ],
            path: "Tests/HiMarkdownTests",
            resources: [.copy("Fixtures")]
        )
    ]
)

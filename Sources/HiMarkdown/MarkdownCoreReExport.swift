// The pure editing engine (edit-plan computers for typing, delimiters, lists,
// tables, line ops, smart punctuation) extracted into its own cross-platform
// library shared with the iOS/iPadOS app. Re-exported so the app's AppKit view
// layer keeps calling `MarkdownBlockEditor`, `MarkdownInlineEditor`, etc.
// without a per-file import.
@_exported import EditorKit

// The HiMarkdown app module re-exports the platform-agnostic engine so the
// hundreds of app files that consume `MarkdownBlock` / `MarkdownSpan` /
// `MarkdownParser` (and the other core value types) see them without each
// adding its own `import MarkdownCore`. This keeps the parser/engine extracted
// into its own SwiftPM library (reusable by the iOS/iPadOS app and any other
// consumer) without scattering an import line across the whole module — and
// keeps future extractions (render, editing) from churning every call site.
//
// Tests that `@testable import HiMarkdown` inherit the re-export too; only the
// standalone `MarkdownCoreTests` imports `MarkdownCore` directly.
@_exported import MarkdownCore
@_exported import MarkdownRender

// PlatformKit's Color/Font/Image/BezierPath aliases are likewise re-exported so
// the renderer and other shared-bound code can migrate from NSColor/NSFont/
// NSImage to the platform aliases in place (a no-op on macOS, where the aliases
// resolve to the AppKit types) ahead of moving into a cross-platform package.
@_exported import PlatformKit

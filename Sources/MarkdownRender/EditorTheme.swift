import Foundation
import MarkdownCore
import PlatformKit

/// A themeable color slot in the editor. Each token resolves to a concrete
/// color via `ThemePalette`, falling back to the system semantic color when a
/// theme does not specify it (so the built-in "System" theme — which specifies
/// nothing — reproduces the default appearance exactly).
public enum ThemeColorToken: String, Codable, CaseIterable, Sendable {
    case background        // editor canvas
    case text              // primary body text
    case heading           // all heading levels
    case secondaryText     // markup, quotes, metadata
    case accent            // accent markup, TOC, emphasis cues
    case link              // links
    case codeBackground    // inline-code background panels
    case codeText          // code text
    case mathSource        // editable display-math source text
    case highlight         // ==mark== / <mark> background tint
    // Code syntax-highlight token colors (fenced/indented code blocks).
    case syntaxKeyword
    case syntaxString
    case syntaxNumber
    case syntaxComment
    case syntaxType
    case syntaxAttribute

    /// The system semantic color used when a theme leaves this token unset.
    /// For syntax tokens this is the system code theme's color; a theme only
    /// recolors syntax highlighting for the tokens it explicitly sets.
    public var semanticDefault: PlatformColor {
        switch self {
        case .background: return .editorBackground
        case .text: return .primaryLabel
        case .heading: return .primaryLabel
        case .secondaryText: return .secondaryLabelText
        case .accent: return .accentControl
        case .link: return .linkText
        case .codeBackground: return .codeSurface
        case .codeText: return .primaryLabel
        case .mathSource: return .primaryLabel
        case .highlight: return .systemYellow
        case .syntaxKeyword: return .systemPink
        case .syntaxString: return .systemGreen
        case .syntaxNumber: return .systemOrange
        case .syntaxComment: return .secondaryLabelText
        case .syntaxType: return .systemTeal
        case .syntaxAttribute: return .systemPurple
        }
    }

    /// The theme token that overrides a syntax-highlight token kind, or `nil`
    /// for kinds left to the code theme (identifier, punctuation).
    public static func token(forSyntaxKind kind: SyntaxToken.Kind) -> ThemeColorToken? {
        switch kind {
        case .keyword: return .syntaxKeyword
        case .string: return .syntaxString
        case .number: return .syntaxNumber
        case .comment: return .syntaxComment
        case .type: return .syntaxType
        case .attribute: return .syntaxAttribute
        case .identifier, .punctuation: return nil
        }
    }
}

/// A named color theme. `colors` maps a token's raw value to a hex string;
/// missing tokens fall back to their semantic default, so a theme only needs to
/// specify the slots it wants to override. User themes are mutable and
/// persisted; built-in themes ship with the app.
public struct EditorTheme: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var name: String
    public var isBuiltIn: Bool
    /// Token raw value → hex string.
    public var colors: [String: String]
    /// The appearance this theme is designed for: `false` forces light, `true`
    /// forces dark, `nil` follows the system. A theme with a fixed background
    /// must set this so the canvas chrome (sidebar, toolbar) and the dynamic
    /// system colors of any tokens it leaves unset resolve against the intended
    /// side rather than the system's — otherwise e.g. a dark theme in light mode
    /// gets near-black headings on a dark canvas. Decoded as `nil` when absent,
    /// so themes persisted before this field stay system-following.
    public var prefersDarkAppearance: Bool?
    /// Body/heading font family this theme prefers, used when the user has not
    /// set an explicit editor font. Lets a theme carry a typographic identity
    /// (e.g. a serif reading face) rather than differing only by color.
    /// Decoded as `nil` when absent, so older persisted themes stay on the
    /// system font.
    public var bodyFontName: String?
    /// Code/monospace font family this theme prefers (same precedence rule as
    /// `bodyFontName`).
    public var codeFontName: String?

    public init(
        id: UUID = UUID(),
        name: String,
        isBuiltIn: Bool = false,
        prefersDarkAppearance: Bool? = nil,
        bodyFontName: String? = nil,
        codeFontName: String? = nil,
        colors: [String: String] = [:]
    ) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
        self.prefersDarkAppearance = prefersDarkAppearance
        self.bodyFontName = bodyFontName
        self.codeFontName = codeFontName
        self.colors = colors
    }

    public func hex(for token: ThemeColorToken) -> String? {
        colors[token.rawValue]
    }

    public mutating func setHex(_ hex: String?, for token: ThemeColorToken) {
        if let hex {
            colors[token.rawValue] = hex
        } else {
            colors.removeValue(forKey: token.rawValue)
        }
    }

    /// Localized display name. Takes a `localize` closure (rather than the app's
    /// global `L`) so this type carries no app dependency and can move into the
    /// renderer package; the app passes its localizer.
    public func displayName(localize: (String) -> String = { $0 }) -> String {
        isBuiltIn ? localize(name) : name
    }
}

/// Resolves a theme's tokens to concrete `NSColor`s, falling back to each
/// token's system semantic color when the theme does not specify it.
///
/// Colors are resolved once at init into a lookup table, so `color(_:)` — which
/// the renderer calls per styled span — is a dictionary read rather than a hex
/// parse. Without this, a custom theme on a large document re-parsed hex
/// thousands of times per render.
public struct ThemePalette: Equatable,  Sendable {
    public let theme: EditorTheme
    private let resolved: [ThemeColorToken: PlatformColor]
    private let contrastBoost: Bool

    /// `contrastBoost` post-processes the resolved map for the system Increase
    /// Contrast setting — see `ThemePalette+ContrastBoost.swift` — rather than
    /// switching to the dedicated `.highContrast`/`.highContrastDark` themes,
    /// matching how the system setting reads elsewhere ("make what I'm
    /// looking at higher-contrast," not "replace my chosen appearance").
    public init(theme: EditorTheme, contrastBoost: Bool = false) {
        self.theme = theme
        self.contrastBoost = contrastBoost
        var semanticTokens: Set<ThemeColorToken> = []
        var map: [ThemeColorToken: PlatformColor] = [:]
        for token in ThemeColorToken.allCases {
            if let hex = theme.hex(for: token), let color = ThemeColor.color(fromHex: hex) {
                map[token] = color
            } else {
                map[token] = token.semanticDefault
                if contrastBoost { semanticTokens.insert(token) }
            }
        }
        self.resolved = contrastBoost ? Self.applyingContrastBoost(to: map, semanticTokens: semanticTokens) : map
    }

    public func color(_ token: ThemeColorToken) -> PlatformColor {
        resolved[token] ?? token.semanticDefault
    }

    /// A softer shade of the table header fill for alternate body rows.
    public var tableStripeFill: PlatformColor {
        color(.codeBackground).withAlphaComponent(0.45)
    }

    // Compare the inputs to color resolution so an open editor restyles when
    // contrast changes, without comparing dynamic color provider instances.
    public static func == (lhs: ThemePalette, rhs: ThemePalette) -> Bool {
        lhs.theme == rhs.theme && lhs.contrastBoost == rhs.contrastBoost
    }
}

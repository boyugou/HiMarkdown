import Foundation
import PlatformKit
import MarkdownCore

/// Lookup tables backing `InlineMathRenderer`. Maps LaTeX command names (without
/// the leading backslash) to single Unicode glyphs, and individual characters to
/// their Unicode super/subscript forms where such forms exist.
public enum InlineMathSymbols {
    /// LaTeX command name (no backslash) to its Unicode replacement glyph.
    public static let commands: [String: String] = [
        // Lowercase Greek
        "alpha": "\u{03B1}", "beta": "\u{03B2}", "gamma": "\u{03B3}",
        "delta": "\u{03B4}", "epsilon": "\u{03F5}", "varepsilon": "\u{03B5}",
        "zeta": "\u{03B6}", "eta": "\u{03B7}", "theta": "\u{03B8}",
        "iota": "\u{03B9}", "kappa": "\u{03BA}", "lambda": "\u{03BB}",
        "mu": "\u{03BC}", "nu": "\u{03BD}", "xi": "\u{03BE}",
        "pi": "\u{03C0}", "rho": "\u{03C1}", "sigma": "\u{03C3}",
        "tau": "\u{03C4}", "upsilon": "\u{03C5}", "phi": "\u{03D5}",
        "varphi": "\u{03C6}", "chi": "\u{03C7}", "psi": "\u{03C8}",
        "omega": "\u{03C9}",
        // Uppercase Greek
        "Gamma": "\u{0393}", "Delta": "\u{0394}", "Theta": "\u{0398}",
        "Lambda": "\u{039B}", "Xi": "\u{039E}", "Pi": "\u{03A0}",
        "Sigma": "\u{03A3}", "Upsilon": "\u{03A5}", "Phi": "\u{03A6}",
        "Psi": "\u{03A8}", "Omega": "\u{03A9}",
        // Operators and relations
        "times": "\u{00D7}", "div": "\u{00F7}", "pm": "\u{00B1}",
        "mp": "\u{2213}", "cdot": "\u{00B7}", "ast": "\u{2217}",
        "star": "\u{22C6}", "leq": "\u{2264}", "le": "\u{2264}",
        "geq": "\u{2265}", "ge": "\u{2265}", "neq": "\u{2260}",
        "ne": "\u{2260}", "approx": "\u{2248}", "equiv": "\u{2261}",
        "sim": "\u{223C}", "propto": "\u{221D}", "infty": "\u{221E}",
        "partial": "\u{2202}", "nabla": "\u{2207}", "sum": "\u{2211}",
        "prod": "\u{220F}", "int": "\u{222B}", "oint": "\u{222E}",
        "sqrt": "\u{221A}", "in": "\u{2208}", "notin": "\u{2209}",
        "ni": "\u{220B}", "subset": "\u{2282}", "supset": "\u{2283}",
        "subseteq": "\u{2286}", "supseteq": "\u{2287}",
        "cup": "\u{222A}", "cap": "\u{2229}", "emptyset": "\u{2205}",
        "rightarrow": "\u{2192}", "to": "\u{2192}", "leftarrow": "\u{2190}",
        "gets": "\u{2190}", "leftrightarrow": "\u{2194}",
        "Rightarrow": "\u{21D2}", "Leftarrow": "\u{21D0}",
        "Leftrightarrow": "\u{21D4}", "mapsto": "\u{21A6}",
        "forall": "\u{2200}", "exists": "\u{2203}", "neg": "\u{00AC}",
        "land": "\u{2227}", "lor": "\u{2228}", "wedge": "\u{2227}",
        "vee": "\u{2228}", "angle": "\u{2220}", "perp": "\u{22A5}",
        "parallel": "\u{2225}", "cdots": "\u{22EF}", "ldots": "\u{2026}",
        "dots": "\u{2026}", "prime": "\u{2032}", "circ": "\u{2218}",
        "bullet": "\u{2219}", "oplus": "\u{2295}", "otimes": "\u{2297}",
        // Greek variants
        "varsigma": "\u{03C2}", "vartheta": "\u{03D1}", "varrho": "\u{03F1}",
        "varpi": "\u{03D6}", "varkappa": "\u{03F0}", "digamma": "\u{03DD}",
        // Relations
        "cong": "\u{2245}", "simeq": "\u{2243}", "asymp": "\u{224D}",
        "doteq": "\u{2250}", "ll": "\u{226A}", "gg": "\u{226B}",
        "prec": "\u{227A}", "succ": "\u{227B}", "preceq": "\u{2AAF}",
        "succeq": "\u{2AB0}", "subsetneq": "\u{228A}", "supsetneq": "\u{228B}",
        "sqsubseteq": "\u{2291}", "sqsupseteq": "\u{2292}", "models": "\u{22A8}",
        "vdash": "\u{22A2}", "dashv": "\u{22A3}", "mid": "\u{2223}",
        "nmid": "\u{2224}",
        // Operators and sets
        "setminus": "\u{2216}", "uplus": "\u{228E}", "sqcup": "\u{2294}",
        "sqcap": "\u{2293}", "triangleleft": "\u{25C3}", "triangleright": "\u{25B9}",
        "wr": "\u{2240}", "amalg": "\u{2A3F}", "dagger": "\u{2020}",
        "ddagger": "\u{2021}", "top": "\u{22A4}", "bot": "\u{22A5}",
        "surd": "\u{221A}", "triangle": "\u{25B3}", "square": "\u{25A1}",
        "diamond": "\u{22C4}", "Box": "\u{25A1}",
        // Big operators
        "bigcup": "\u{22C3}", "bigcap": "\u{22C2}", "bigoplus": "\u{2A01}",
        "bigotimes": "\u{2A02}", "bigodot": "\u{2A00}", "bigwedge": "\u{22C0}",
        "bigvee": "\u{22C1}", "bigsqcup": "\u{2A06}", "coprod": "\u{2210}",
        "iint": "\u{222C}", "iiint": "\u{222D}",
        // Arrows
        "Longrightarrow": "\u{27F9}", "Longleftarrow": "\u{27F8}",
        "longrightarrow": "\u{27F6}", "longleftarrow": "\u{27F5}",
        "iff": "\u{27FA}", "implies": "\u{27F9}", "uparrow": "\u{2191}",
        "downarrow": "\u{2193}", "updownarrow": "\u{2195}", "hookrightarrow": "\u{21AA}",
        "hookleftarrow": "\u{21A9}", "nearrow": "\u{2197}", "searrow": "\u{2198}",
        "swarrow": "\u{2199}", "nwarrow": "\u{2196}",
        // Letter-like and miscellaneous
        "hbar": "\u{210F}", "ell": "\u{2113}", "Re": "\u{211C}",
        "Im": "\u{2111}", "wp": "\u{2118}", "aleph": "\u{2135}",
        "complement": "\u{2201}", "therefore": "\u{2234}", "because": "\u{2235}",
        "degree": "\u{00B0}", "vdots": "\u{22EE}", "ddots": "\u{22F1}",
        "langle": "\u{27E8}", "rangle": "\u{27E9}", "lceil": "\u{2308}",
        "rceil": "\u{2309}", "lfloor": "\u{230A}", "rfloor": "\u{230B}",
        "backslash": "\u{005C}", "flat": "\u{266D}", "sharp": "\u{266F}",
        "natural": "\u{266E}", "clubsuit": "\u{2663}", "diamondsuit": "\u{2666}",
        "heartsuit": "\u{2665}", "spadesuit": "\u{2660}"
    ]

    /// Characters that have a dedicated Unicode superscript form.
    public static let superscripts: [Character: Character] = [
        "0": "\u{2070}", "1": "\u{00B9}", "2": "\u{00B2}", "3": "\u{00B3}",
        "4": "\u{2074}", "5": "\u{2075}", "6": "\u{2076}", "7": "\u{2077}",
        "8": "\u{2078}", "9": "\u{2079}", "+": "\u{207A}", "-": "\u{207B}",
        "=": "\u{207C}", "(": "\u{207D}", ")": "\u{207E}", "n": "\u{207F}",
        "i": "\u{2071}"
    ]

    /// Characters that have a dedicated Unicode subscript form.
    public static let subscripts: [Character: Character] = [
        "0": "\u{2080}", "1": "\u{2081}", "2": "\u{2082}", "3": "\u{2083}",
        "4": "\u{2084}", "5": "\u{2085}", "6": "\u{2086}", "7": "\u{2087}",
        "8": "\u{2088}", "9": "\u{2089}", "+": "\u{208A}", "-": "\u{208B}",
        "=": "\u{208C}", "(": "\u{208D}", ")": "\u{208E}",
        "a": "\u{2090}", "e": "\u{2091}", "i": "\u{1D62}", "o": "\u{2092}",
        "x": "\u{2093}", "n": "\u{2099}"
    ]
}

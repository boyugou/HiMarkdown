import Foundation

/// Builds the self-contained HTML document used to run Mermaid inside an
/// offscreen WebKit view. Keeping this separate from the renderer makes the
/// escaping and theme decisions reviewable without touching queue/cache logic.
public enum MermaidDiagramHarness {
    /// `transparentBackground` renders the page (and thus the snapshot) with no
    /// fill, so the diagram blends onto whatever surface it is drawn over — used
    /// in-editor on iOS, where the rendered diagram sits on the code-block panel
    /// and an opaque white page would show as a stark white box. macOS keeps the
    /// solid page (its offscreen web view is opaque), and export is unaffected
    /// (it reads the `<svg>` element, not a page snapshot).
    public static func html(
        source: String,
        theme: String,
        vendoredJS: String,
        transparentBackground: Bool = false
    ) -> String {
        let jsString = encodedJavaScriptString(source)
        let bg = transparentBackground ? "transparent" : (theme == "dark" ? "#1e1e1e" : "#ffffff")
        let fg = theme == "dark" ? "#e0e0e0" : "#222222"
        // iOS WebKit otherwise applies a default ~980px layout viewport and
        // shrink-to-fits the page into the snapshot frame, rendering the diagram
        // tiny in a large blank region. A locked 1:1 viewport makes the offscreen
        // layout match the frame so the snapshot frames the diagram at its true
        // size. Only the iOS in-editor snapshot path (transparentBackground) needs
        // it; macOS reads the `<svg>` for export and already lays out 1:1.
        let viewportMeta = transparentBackground
            ? "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0, maximum-scale=1.0\">"
            : ""
        return """
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        \(viewportMeta)
        <style>
          html, body { margin: 0; padding: 0; background: \(bg); color: \(fg);
                       font-family: -apple-system, BlinkMacSystemFont, sans-serif; }
          /* A scroll bar that takes space would shrink the diagram, which is as
             wide as the page, and leave the picture empty below it. */
          html { overflow: hidden; }
          #host { padding: 12px; display: inline-block; }
          svg { display: block; max-width: none; }
        </style>
        </head><body>
        <div id="host"></div>
        <script>\(vendoredJS)</script>
        <script>
          (async () => {
            try {
              // 'strict' (Mermaid's default) HTML-escapes diagram labels, so a
              // malicious label like <img src=x onerror=...> in untrusted .md
              // can't emit active HTML into the rendered SVG — which is drawn
              // offscreen here and, on export, inlined verbatim into a shared
              // HTML/PDF artifact. The cost is that HTML in labels (e.g. <br>)
              // renders as literal text; security outweighs that fidelity.
              // htmlLabels:false forces Mermaid to render node/edge label text as
              // native SVG <text> instead of HTML inside <foreignObject>. WKWebView's
              // takeSnapshot does not reliably rasterize <foreignObject> HTML, so with
              // the default htmlLabels the shapes capture but the labels come out
              // blank. Native <text> rasterizes correctly. Applied per-diagram-type
              // (flowchart/class/state) since the top-level flag does not cover them all.
              window.mermaid.initialize({
                startOnLoad: false,
                securityLevel: 'strict',
                theme: '\(theme)',
                htmlLabels: false,
                flowchart: { htmlLabels: false },
                class: { htmlLabels: false },
                state: { htmlLabels: false }
              });
              const src = \(jsString);
              const { svg } = await window.mermaid.render('\(identifier(for: source))', src);
              document.getElementById('host').innerHTML = svg;
              const el = document.querySelector('svg');
              // Mermaid lays out label text against the document's web fonts; the
              // SVG's geometry (and the bounding box used to size the snapshot)
              // is only correct once those fonts have loaded. Snapshotting before
              // then captures the shapes with empty or mis-measured labels, so the
              // readiness signal is withheld until fonts settle and two animation
              // frames have flushed the resulting glyph paint.
              if (document.fonts && document.fonts.ready) {
                try { await document.fonts.ready; } catch (e) {}
              }
              // Let layout/paint settle before reading geometry. `requestAnimationFrame`
              // is paused in the off-screen render window (rAF only fires for visible
              // windows), so awaiting it alone hangs forever and the render times out;
              // race it with a timer that always fires, taking whichever lands first.
              await new Promise(r => {
                requestAnimationFrame(() => requestAnimationFrame(r));
                setTimeout(r, 100);
              });
              const bb = el.getBoundingClientRect();
              window.__mermaidReady = { ok: true, width: Math.ceil(bb.width) + 24, height: Math.ceil(bb.height) + 24 };
            } catch (e) {
              window.__mermaidReady = { ok: false, error: String(e) };
            }
          })();
        </script>
        </body></html>
        """
    }

    /// The rules in a diagram's stylesheet start with this. Diagrams that share it
    /// take each other's colors when an export puts them in one page.
    private static func identifier(for source: String) -> String {
        let hash = source.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        return "diagram-" + String(hash, radix: 16)
    }

    private static func encodedJavaScriptString(_ source: String) -> String {
        guard let data = try? JSONEncoder().encode(source),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }
}

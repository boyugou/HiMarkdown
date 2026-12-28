import Foundation

/// The page in which Mermaid draws one diagram. The page holds the script. A diagram can name
/// pictures on the web, and drawing it must not tell anybody, so the page's policy forbids to load.
enum DiagramPage {
    static func html(source: String, look: DiagramLook, script: String) -> String {
        let ownTheme = ownTheme(in: source)
        // A theme that the diagram names expects a page of its own kind behind it.
        let paper = ownTheme.map { $0.contains("dark") }
            .flatMap { $0 == look.isDark ? nil : $0 ? "#1f2020" : "#ffffff" }
        return """
        <!DOCTYPE html>
        <html><head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1, shrink-to-fit=no">
        <meta http-equiv="Content-Security-Policy"
              content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:">
        <style>
          html, body { margin: 0; padding: 0; background: transparent; color: \(look.text.hex);
                       font-family: \(DiagramLook.typeface); font-size: \(look.textSize)px; }
          /* A scroll bar that takes space would leave less for the diagram. */
          html { overflow: hidden; }
          #host { display: inline-block; \(paper.map { "padding: 12px; background: \($0); border-radius: 6px;" } ?? "") }
          svg { display: block; max-width: none; }
        </style>
        </head><body>
        <div id="host"></div>
        <script>\(script)</script>
        <script>
          (async () => {
            try {
              window.mermaid.initialize(\(json(look.mermaidOptions(keepsOwnTheme: ownTheme != nil))));
              const { svg } = await window.mermaid.render('\(identifier(source: source, look: look))', \(json(source)));
              const host = document.getElementById('host');
              host.innerHTML = svg;
              const drawing = host.querySelector('svg');
              \(ownTheme == nil ? style(of: look, for: "drawing") : "")
              // The names in a flow of quantities go above the flow, which would cover them.
              drawing.querySelectorAll('.node-labels').forEach(labels => labels.parentNode.append(labels));
              // Dates on the axis of a chart that would run into each other.
              for (const axis of drawing.querySelectorAll('.grid')) {
                let end = -Infinity;
                for (const date of axis.querySelectorAll('.tick text')) {
                  const place = date.getBoundingClientRect();
                  if (place.left < end + 6) date.remove(); else end = place.right;
                }
              }
              // A page that is not on the screen gets no animation frames, so a timer waits for the layout.
              if (document.fonts) await document.fonts.ready;
              await new Promise(done => setTimeout(done, 60));
              // Some types keep room for a title that is not there.
              const frame = drawing.viewBox.baseVal, content = drawing.getBBox(), margin = 8;
              const left = Math.max(frame.x, content.x - margin), top = Math.max(frame.y, content.y - margin);
              const width = Math.min(frame.x + frame.width, content.x + content.width + margin) - left;
              const height = Math.min(frame.y + frame.height, content.y + content.height + margin) - top;
              if (width > 0 && height > 0) {
                const scale = drawing.getBoundingClientRect().width / frame.width;
                drawing.setAttribute('viewBox', [left, top, width, height].join(' '));
                drawing.setAttribute('width', width * scale);
                drawing.setAttribute('height', height * scale);
                drawing.style.maxWidth = '';
              }
              const size = host.getBoundingClientRect();
              // In a web page, a diagram that is wider than the column becomes smaller.
              const copy = drawing.cloneNode(true);
              copy.style.maxWidth = '100%';
              copy.style.height = 'auto';
              \(paper.map { "copy.style.background = '\($0)'; copy.style.padding = '12px';" } ?? "")
              window.diagram = JSON.stringify({ width: size.width, height: size.height, svg: copy.outerHTML });
            } catch (error) {
              window.diagram = JSON.stringify({ error: String(error) });
            }
          })();
        </script>
        </body></html>
        """
    }

    /// The style sheet goes into the drawing and counts only there: an exported page holds several.
    private static func style(of look: DiagramLook, for drawing: String) -> String {
        """
        const style = document.createElementNS('http://www.w3.org/2000/svg', 'style');
        style.textContent = '#' + \(drawing).id + ' {' + \(json(look.styleSheet)) + '}';
        \(drawing).prepend(style);
        """
    }

    /// The theme that a directive or the diagram's front matter asks for.
    static func ownTheme(in source: String) -> String? {
        let patterns = [
            #"%%\{\s*init(?:ialize)?\s*:[\s\S]*?['"]?theme['"]?\s*:\s*['"]?([\w-]+)"#,
            #"^\s*---\s*\n[\s\S]*?\n\s*theme\s*:\s*['"]?([\w-]+)[\s\S]*?\n\s*---"#,
        ]
        for pattern in patterns {
            guard let expression = try? NSRegularExpression(pattern: pattern),
                  let match = expression.firstMatch(
                      in: source, range: NSRange(location: 0, length: (source as NSString).length)
                  ) else { continue }
            return (source as NSString).substring(with: match.range(at: 1))
        }
        return nil
    }

    /// The rules in a diagram's style sheet start with this. Diagrams that share it take each
    /// other's colors when an export puts them in one page.
    private static func identifier(source: String, look: DiagramLook) -> String {
        let key = source + look.page.hex + look.text.hex + "\(look.textSize)"
        let hash = key.utf8.reduce(0xCBF2_9CE4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01B3 }
        return "diagram-" + String(hash, radix: 16)
    }

    /// As a value in a script. Without a "<", no text can end the script or begin a comment.
    private static func json(_ value: Any) -> String {
        let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys])
        let text = data.flatMap { String(data: $0, encoding: .utf8) } ?? "null"
        return text.replacingOccurrences(of: "<", with: "\\u003c")
    }
}

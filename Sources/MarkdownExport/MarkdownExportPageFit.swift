/// Paper cannot be scrolled sideways, so whatever is wider than the page has to
/// become narrower. Otherwise its right part is missing without a notice.
public enum MarkdownExportPageFit {
    /// WebKit lays out a printed page a quarter wider than the paper and draws it
    /// smaller by that much.
    public static let printLayoutScale = 1.25

    /// The body of a JavaScript function for a loaded page that uses its print
    /// styles. Its argument `pageWidth` is the width of the text on paper, in
    /// points. Wide tables and formulas are drawn smaller. A table whose text
    /// would be smaller than half its size also breaks inside its words.
    ///
    /// WebKit does not make text smaller than 9 pixels unless the size itself is
    /// given in pixels. Tables therefore get such a size, which their spacing
    /// follows. The size of a formula depends on the text around it, so it is
    /// fixed in pixels before the formula is zoomed.
    public static let script = """
    const smallest = 0.5;
    const body = document.body;
    const [width, sizing] = [body.style.width, body.style.boxSizing];
    body.style.boxSizing = 'border-box';
    body.style.width = pageWidth * \(printLayoutScale) + 'px';
    if (document.documentElement.scrollWidth > pageWidth * \(printLayoutScale)) {
      for (const element of document.querySelectorAll('table, .math-block')) {
        if (element.parentElement.closest('table')) continue;
        // Alone in a box, only this element can make the box overflow.
        const box = document.createElement('div');
        element.before(box);
        box.append(element);
        if (box.scrollWidth > box.clientWidth) {
          const isTable = element.matches('table');
          const textSize = parseFloat(getComputedStyle(element).fontSize);
          for (const svg of isTable ? [] : element.querySelectorAll(':scope svg:not(svg svg)')) {
            const size = svg.getBoundingClientRect();
            svg.style[svg.getAttribute('width') === '100%' ? 'minWidth' : 'width'] = size.width + 'px';
            svg.style.height = size.height + 'px';
          }
          let scale = 1;
          const draw = value => {
            scale = value;
            if (isTable) element.style.fontSize = textSize * value + 'px';
            else element.style.zoom = value;
          };
          // Small text is set wider than its size suggests, so one step is not enough.
          const shrink = () => {
            for (let step = 0; step < 8 && box.scrollWidth > box.clientWidth; step++) {
              draw(scale * box.clientWidth / box.scrollWidth * 0.995);
            }
          };
          shrink();
          if (isTable && scale < smallest) {
            for (const cell of element.querySelectorAll('th, td')) cell.style.overflowWrap = 'anywhere';
            draw(smallest);
            shrink();
          }
        }
        box.replaceWith(element);
      }
    }
    [body.style.width, body.style.boxSizing] = [width, sizing];
    """
}

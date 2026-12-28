/// Prepares a loaded page for paper. Paper cannot be scrolled sideways, so whatever
/// is wider than the page has to become narrower. Otherwise its right part is
/// missing without a notice.
public enum MarkdownExportPageFit {
    /// WebKit lays out a printed page a quarter wider than the paper and draws it
    /// smaller by that much.
    public static let printLayoutScale = 1.25

    /// The body of a JavaScript function for a loaded page that uses its print
    /// styles. Its arguments `pageWidth` and `pageHeight` are the size of the text on
    /// paper, in points. Wide tables and formulas are drawn smaller. A table whose text
    /// would be smaller than half its size also breaks inside its words.
    ///
    /// WebKit does not make text smaller than 9 pixels unless the size itself is
    /// given in pixels. Tables therefore get such a size, which their spacing
    /// follows. The size of a formula depends on the text around it, so it is
    /// fixed in pixels before the formula is zoomed.
    ///
    /// WebKit decodes a large picture in view after it has drawn the page, and a
    /// print does not wait for that: the picture would be missing.
    public static let script = """
    for (const picture of document.images) picture.decoding = 'sync';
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
    \(keepWithNext)
    [body.style.width, body.style.boxSizing] = [width, sizing];
    """

    /// WebKit ignores `break-after: avoid`, so a heading can be the last line of a page,
    /// and so can the line above the footnotes.
    /// It does not divide a box with `break-inside: avoid`. Each of them therefore
    /// gets an empty box as high as the text it must stay with, and the same height
    /// as a negative margin, so that nothing moves.
    private static let keepWithNext = """
    const paper = pageHeight * \(printLayoutScale);
    const rule = document.createElement('style');
    rule.textContent = '[data-keeps-next] { break-inside: avoid; } [data-keeps-next]::after { content: ""; '
      + 'display: block; height: var(--next); margin-bottom: calc(-1 * var(--next)); }';
    document.head.append(rule);
    const next = element => {
      do element = element.nextElementSibling; while (element && !element.getBoundingClientRect().height);
      return element;
    };
    const kept = new Map();
    // The height from the top of an element to the first place where a page can end.
    const start = element => {
      const { top, height } = element.getBoundingClientRect();
      if (kept.has(element)) return kept.get(element);
      const style = getComputedStyle(element);
      if (height <= paper && (style.breakInside === 'avoid' || element.querySelector(':scope > img'))) return height;
      if (element.matches('table') && element.rows.length > 1) {
        return element.rows[1].getBoundingClientRect().bottom - top;
      }
      const first = element.matches('ul, ol, dl, div, section') && element.firstElementChild;
      if (first) return first.getBoundingClientRect().top - top + start(first);
      return Math.min(height, 3 * (parseFloat(style.lineHeight) || 24));
    };
    // The line above the footnotes is the border of their section, which can be
    // divided from the first note. An element of its own can stay with it.
    for (const notes of document.querySelectorAll('.footnotes')) {
      const { borderTop, paddingTop } = getComputedStyle(notes);
      const line = document.createElement('div');
      Object.assign(line.style, { borderTop, paddingTop });
      Object.assign(notes.style, { borderTop: 'none', paddingTop: '0' });
      notes.prepend(line);
    }
    // From the end, because a heading may stand before another heading.
    const headings = document.querySelectorAll('h1, h2, h3, h4, h5, h6, .footnotes > :first-child');
    for (const heading of Array.from(headings).reverse()) {
      const following = next(heading);
      if (!following) continue;
      const { top, bottom } = heading.getBoundingClientRect();
      const height = following.getBoundingClientRect().top - bottom + start(following);
      kept.set(heading, bottom - top + height);
      if (height > paper / 2 || getComputedStyle(heading).backgroundColor !== 'rgba(0, 0, 0, 0)'
        || getComputedStyle(heading, '::after').content !== 'none') continue;
      heading.style.setProperty('--next', height + 'px');
      heading.dataset.keepsNext = '';
    }
    """
}

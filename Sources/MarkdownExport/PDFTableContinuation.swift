import CoreGraphics

/// WebKit prints the header of a table only on its first page. This divides a long
/// table into consecutive tables that each fit on a page and begin with the header.
enum PDFTableContinuation {
    /// The arguments for `split`, or nil when every table ends on the page it
    /// begins on. All lengths are in CSS pixels.
    static func arguments(for layout: PDFLayout, in boxes: PDFPaintedBoxes) -> [String: Any]? {
        let pages = boxes[layout.page]
        guard let top = pages.map(\.rect.maxY).max(), let bottom = pages.map(\.rect.minY).min(),
              let pageWidth = pages.first?.rect.width,
              let rulerWidth = boxes[layout.ruler].first?.rect.width, rulerWidth > 0 else { return nil }
        let pixels = 50 / rulerWidth
        let long = layout.tables.enumerated().compactMap { index, table -> [String: Any]? in
            guard let header = boxes[table.header].first, let end = boxes[table.lastRow].last,
                  end.page != header.page else { return nil }
            return ["index": index, "room": (header.rect.maxY - bottom) * pixels]
        }
        guard !long.isEmpty else { return nil }
        return ["long": long, "pageWidth": pageWidth * pixels, "pageHeight": (top - bottom) * pixels]
    }

    /// The body of a JavaScript function that divides the first of the tables, or
    /// all of them if `all` is set, and returns whether there was one to divide. It
    /// runs after the page lost the colors of the measurement.
    ///
    /// The heights of the rows come from the page, laid out as wide as on paper:
    /// WebKit makes a printed row higher where a page ends.
    static let split = #"""
    const { tables } = globalThis.pdfLayout;
    // Cell borders that are shared, and lengths that the print rounds.
    const allowance = 3;
    function rowsPerPage(table, room) {
      const rows = Array.from(table.tBodies[0].rows);
      const tops = rows.map(row => row.getBoundingClientRect().top);
      const { top, bottom } = table.getBoundingClientRect();
      const header = tops[0] - top;
      const fullPage = pageHeight - allowance - header;
      let left = room - allowance - header;
      const breaks = [];
      for (let row = 0; row < rows.length; row++) {
        const height = (tops[row + 1] ?? bottom) - tops[row];
        // A single row that is higher than a page needs WebKit's own fragmentation.
        if (height > fullPage) return [];
        if (height > left) {
          if (row > (breaks.at(-1) ?? 0)) breaks.push(row);
          left = fullPage;
        }
        left -= height;
      }
      return breaks;
    }
    function divide(first, breaks) {
      const originalHead = first.tHead;
      const rows = Array.from(first.tBodies[0].rows);
      const colgroup = document.createElement("colgroup");
      for (const cell of originalHead.rows[0].cells) {
        const column = document.createElement("col");
        column.style.width = cell.getBoundingClientRect().width + "px";
        colgroup.append(column);
      }
      const width = first.getBoundingClientRect().width;
      first.prepend(colgroup);
      first.style.setProperty("table-layout", "fixed", "important");
      first.style.setProperty("box-sizing", "border-box", "important");
      first.style.setProperty("width", width + "px", "important");
      let previous = first;
      breaks.forEach((start, index) => {
        const table = first.cloneNode(false);
        table.removeAttribute("id");
        table.style.marginTop = "0";
        const header = originalHead.cloneNode(true);
        header.removeAttribute("id");
        header.querySelectorAll("[id]").forEach(element => element.removeAttribute("id"));
        table.append(colgroup.cloneNode(true), header);
        const body = table.createTBody();
        // Preserve the source table's odd/even row striping.
        if (start % 2) body.insertRow().hidden = true;
        body.append(...rows.slice(start, breaks[index + 1] ?? rows.length));
        // A table's background can paint across WebKit's page break
        // spacer. Keep the break on a transparent, empty sibling.
        const pageBreak = document.createElement("div");
        pageBreak.style.cssText = "page-break-before: always; break-before: page; height: 0;";
        previous.after(pageBreak, table);
        previous = table;
      });
    }
    const page = document.documentElement;
    const style = page.getAttribute("style");
    page.style.setProperty("width", pageWidth + "px", "important");
    let divided = false;
    for (const { index, room } of long) {
      const breaks = rowsPerPage(tables[index], room);
      if (!breaks.length) continue;
      divide(tables[index], breaks);
      divided = true;
      if (!all) break;
    }
    if (style === null) page.removeAttribute("style"); else page.setAttribute("style", style);
    return divided;
    """#
}

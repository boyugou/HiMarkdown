import PDFKit
@preconcurrency import WebKit

/// WebKit prints a table header only on its first page. Measure the native
/// print layout before splitting a long table into consecutive printed tables.
@MainActor
enum MarkdownPDFTablePagination {
    private static let world = WKContentWorld.world(name: "HiMarkdown PDF tables")

    static func prepare(
        in webView: WKWebView,
        printProbe: (URL) async throws -> Void
    ) async throws {
        let originalMedia = webView.mediaType
        webView.mediaType = "print"
        defer { webView.mediaType = originalMedia }
        let prefix = "https://himarkdown.invalid/\(UUID().uuidString)/"
        let result = try await webView.callAsyncJavaScript(
            markTables, arguments: ["prefix": prefix], in: nil, contentWorld: world
        )
        guard let dimensions = result as? [[Int]] else { throw CocoaError(.coderReadCorrupt) }
        guard !dimensions.isEmpty else { return }

        let probe = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).pdf")
        defer { try? FileManager.default.removeItem(at: probe) }
        try await printProbe(probe)
        let plan = PDFDocument(url: probe).map { pagePlan(for: $0, prefix: prefix, dimensions: dimensions) } ?? []
        _ = try await webView.callAsyncJavaScript(
            applyPlan, arguments: ["plan": plan], in: nil, contentWorld: world
        )
    }

    private struct Footprint {
        let page: Int
        let bounds: CGRect
    }

    private static func pagePlan(
        for document: PDFDocument, prefix: String, dimensions: [[Int]]
    ) -> [[String: Any]] {
        guard document.pageCount > 1 else { return [] }

        var footprints: [String: [Footprint]] = [:]
        for pageIndex in 0..<document.pageCount {
            for annotation in document.page(at: pageIndex)?.annotations ?? [] {
                guard let address = annotation.url?.absoluteString, address.hasPrefix(prefix) else { continue }
                let key = String(address.dropFirst(prefix.count))
                footprints[key, default: []].append(Footprint(page: pageIndex, bounds: annotation.bounds))
            }
        }

        let pageBounds = footprints["page"]?.map(\.bounds) ?? []
        guard let top = pageBounds.map(\.maxY).max(),
              let bottom = pageBounds.map(\.minY).min(),
              let scaleWidth = footprints["scale"]?.first?.bounds.width, scaleWidth > 0 else { return [] }
        let scale = scaleWidth / 50
        let pageHeight = top - bottom
        // Allow for collapsed cell borders and the rounding of the print
        // rect to CSS pixels. Heights come from the print itself, including
        // wrapped text and images, so this margin does not depend on a font.
        let borderAllowance = scale
        let pageAllowance = 3 * scale
        guard pageHeight > pageAllowance else { return [] }

        return dimensions.enumerated().compactMap { index, sizes in
            guard sizes.count == 2, sizes[0] > 0, sizes[1] > 0,
                  let header = footprints["row-\(index)-0"],
                  let headerPosition = header.first else { return nil }
            let rows = (1...sizes[0]).compactMap { footprints["row-\(index)-\($0)"] }
            guard rows.count == sizes[0],
                  rows.contains(where: { $0.contains(where: { $0.page != headerPosition.page }) })
            else { return nil }
            let columns = (0..<sizes[1]).compactMap {
                footprints["column-\(index)-\($0)"]?.first?.bounds.width
            }
            guard columns.count == sizes[1], columns.allSatisfy({ $0 > 0 }),
                  let tableWidth = footprints["table-\(index)"]?.first?.bounds.width
            else { return nil }

            // A row's pitch includes border spacing and padding. Where a
            // page break interrupts the measurement, use a pitch from the
            // same table to recover the gap rather than measuring the break.
            let tableRows = [header] + rows
            let starts = tableRows.map { $0.first }
            let heights = tableRows.map { $0.reduce(0) { $0 + $1.bounds.height } }
            let pitches = zip(starts, starts.dropFirst()).map { start, next -> CGFloat? in
                guard let start, let next, start.page == next.page else { return nil }
                return start.bounds.maxY - next.bounds.maxY
            }
            let rowGap = zip(pitches, heights).compactMap { pitch, height in
                pitch.map { $0 - height }
            }.filter { $0 >= 0 }.min() ?? borderAllowance
            let headerHeight = pitches.first.flatMap { $0 } ?? (heights[0] + rowGap)
            let fullPageRows = pageHeight - pageAllowance - headerHeight - rowGap
            var remaining = headerPosition.bounds.maxY - bottom - pageAllowance - headerHeight
            var breaks: [Int] = []
            var fragmentStart = 0
            for rowIndex in rows.indices {
                let index = rowIndex + 1
                let pitch = index < pitches.count ? pitches[index] : nil
                let height = pitch ?? (heights[index] + rowGap)
                // A single oversize row needs WebKit's own fragmentation.
                guard height <= fullPageRows else { return nil }
                if height > remaining {
                    if rowIndex > fragmentStart {
                        breaks.append(rowIndex)
                        fragmentStart = rowIndex
                    }
                    remaining = fullPageRows
                }
                remaining -= height
            }
            guard !breaks.isEmpty else { return nil }

            return [
                "index": index,
                "breaks": breaks,
                "width": Double(tableWidth / scale),
                "columns": columns.map { Double($0 / scale) }
            ]
        }
    }

    private static let markTables = #"""
    const tables = Array.from(document.querySelectorAll("table")).filter(table => {
      const header = table.tHead;
      const body = table.tBodies[0];
      return !table.parentElement.closest("table") && header?.rows.length === 1
        && table.tBodies.length === 1 && body.rows.length > 0
        && !table.querySelector("caption, colgroup, tfoot, [colspan], [rowspan]")
        && (header.textContent.trim() || header.querySelector("img, svg"));
    });
    if (!tables.length) return [];

    const markers = [];
    const styles = new Map();
    function position(parent) {
      if (styles.has(parent) || getComputedStyle(parent).position !== "static") return;
      styles.set(parent, parent.getAttribute("style"));
      parent.style.setProperty("position", "relative", "important");
    }
    function mark(parent, key, geometry) {
      position(parent);
      const marker = document.createElement("a");
      marker.href = prefix + key;
      marker.style.cssText = "all: initial; position: absolute; display: block; "
        + "color: transparent; font: 1px/1px sans-serif; " + geometry;
      marker.textContent = "\u00a0";
      parent.prepend(marker);
      markers.push(marker);
    }
    mark(document.body, "page", "inset: 0 auto 0 0; width: 1px;");
    mark(document.body, "scale", "top: 0; left: 0; width: 50px; height: 1px;");
    const dimensions = tables.map((table, index) => {
      const header = table.tHead.rows[0];
      mark(table, `table-${index}`, "inset: 0 0 auto 0; height: 1px;");
      const rows = [header, ...table.tBodies[0].rows];
      rows.forEach((row, i) => mark(row.cells[0], `row-${index}-${i}`, "inset: 0 auto 0 0; width: 1px;"));
      Array.from(header.cells).forEach((cell, i) =>
        mark(cell, `column-${index}-${i}`, "inset: 0 0 auto 0; height: 1px;"));
      return [rows.length - 1, header.cells.length];
    });
    globalThis.tablePagination = { tables, markers, styles };
    return dimensions;
    """#

    private static let applyPlan = #"""
    const { tables, markers, styles } = globalThis.tablePagination;
    delete globalThis.tablePagination;
    markers.forEach(marker => marker.remove());
    styles.forEach((style, element) => {
      if (style === null) element.removeAttribute("style");
      else element.setAttribute("style", style);
    });

    for (const { index, breaks, width, columns } of plan) {
      const first = tables[index];
      const originalHead = first.tHead;
      const rows = Array.from(first.tBodies[0].rows);
      const borderWidth = style => parseFloat(style.borderLeftWidth) + parseFloat(style.borderRightWidth);
      const style = getComputedStyle(first);
      const borderFactor = style.borderCollapse === "collapse" ? 0.5 : 1;
      const colgroup = document.createElement("colgroup");
      columns.forEach((width, index) => {
        const column = document.createElement("col");
        const border = borderWidth(getComputedStyle(originalHead.rows[0].cells[index]));
        column.style.width = (width + borderFactor * border) + "px";
        colgroup.append(column);
      });
      first.prepend(colgroup);
      first.style.setProperty("table-layout", "fixed", "important");
      first.style.setProperty("box-sizing", "border-box", "important");
      first.style.setProperty("width", (width + borderFactor * borderWidth(style)) + "px", "important");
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
    """#
}

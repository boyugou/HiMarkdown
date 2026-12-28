/// The scripts that prepare a loaded document for its PDF file and measure
/// where the printed layout puts things. Each is the body of a JavaScript
/// function, and all of them run in one content world.
///
/// To measure, every element of interest gets a background of its own color
/// while the rest of the page becomes invisible. The page is printed like that,
/// and `PDFPaintedBoxes` reads the colors back. Colors and visibility have no
/// influence on layout and no element is added inside the body, so the lines and
/// pages of the real print are exactly the same. A link that wraps has one box
/// for each line.
enum PDFLayoutScripts {
    /// Starts each level 1 heading on a new page, except where nothing stands
    /// before the first one or where the document itself breaks the page there:
    /// that would leave an empty page.
    static let breakBeforeHeadings = """
    const headings = Array.from(document.querySelectorAll("h1"))
      .filter(heading => !heading.closest("blockquote, li, table, details"));
    const shows = element => Array.from(element.getClientRects()).some(box => box.width > 0 && box.height > 0);
    const isFirst = heading => !Array.from(document.body.querySelectorAll("*")).some(element =>
      element.compareDocumentPosition(heading) === Node.DOCUMENT_POSITION_FOLLOWING
        && !element.matches("pre.front-matter, pre.front-matter *") && shows(element));
    function followsBreak(heading) {
      for (let element = heading.previousElementSibling; element; element = element.previousElementSibling) {
        if (["always", "page", "left", "right"].includes(getComputedStyle(element).breakAfter)) return true;
        if (shows(element)) return false;
      }
      return false;
    }
    headings.slice(headings.length && isFirst(headings[0]) ? 1 : 0).filter(heading => !followsBreak(heading))
      .forEach(heading => heading.style.setProperty("break-before", "page", "important"));
    """

    /// Colors the links, the headings, the places that links lead to and, when
    /// `includesTables` is set, the tables with one header row. Returns their
    /// numbers, which are also their colors. `titles` maps the anchor of a heading to
    /// its text, because a formula in a heading is a drawing without text.
    static let paint = """
    const shows = element => Array.from(element.getClientRects()).some(box => box.width > 0 && box.height > 0);
    // An anchor without content has no box. Its place is that of the element
    // around it or after it.
    function place(element) {
      while (element && element !== document.body && !shows(element)) {
        element = element.parentElement === document.body ? element.nextElementSibling : element.parentElement;
      }
      return element === document.body ? null : element;
    }
    function anchor(href) {
      let name = href.slice(1);
      try { name = decodeURIComponent(name); } catch {}
      return name && (document.getElementById(name) ?? document.getElementsByName(name)[0]);
    }
    function address(href) {
      try { return new URL(href).href; } catch { return null; }
    }
    // The background of an inline element is as high as its text, so pictures and
    // blocks inside a link are colored on their own.
    const parts = link => [link, ...Array.from(link.querySelectorAll("*")).filter(element =>
      !element.parentElement.closest("svg")
        && (element.matches("img, svg, video") || getComputedStyle(element).display !== "inline"))];

    // Everything is looked up before the first color is set, so that the page is
    // laid out once.
    const links = [];
    for (const link of document.querySelectorAll("a[href]")) {
      const href = link.getAttribute("href").trim();
      const goal = href.startsWith("#") ? { place: place(anchor(href)) } : { url: address(href) };
      if (goal.place || (goal.url && !goal.url.startsWith("data:"))) links.push({ parts: parts(link), ...goal });
    }
    const headings = Array.from(document.querySelectorAll("h1, h2, h3, h4, h5, h6"))
      .filter(heading => !heading.closest("blockquote, table") && shows(heading));
    const tables = !includesTables ? [] : Array.from(document.querySelectorAll("table")).filter(table => {
      const header = table.tHead;
      const body = table.tBodies[0];
      return !table.parentElement.closest("table") && header?.rows.length === 1
        && table.tBodies.length === 1 && body.rows.length > 0
        && !table.querySelector("caption, colgroup, tfoot, [colspan], [rowspan]")
        && (header.textContent.trim() || header.querySelector("img, svg"));
    });

    const numbers = new Map();
    const styles = [];
    const saveStyle = element => styles.push([element, element.getAttribute("style")]);
    function color(element) {
      if (!element) return null;
      if (numbers.has(element)) return numbers.get(element);
      const number = numbers.size + 1;
      numbers.set(element, number);
      saveStyle(element);
      const look = {
        "transition": "none", "visibility": "visible",
        "background": `rgb(${number >> 16 & 255}, ${number >> 8 & 255}, ${number & 255}) padding-box`,
        "print-color-adjust": "exact", "-webkit-print-color-adjust": "exact",
        "border-color": "transparent", "box-shadow": "none",
        "color": "transparent", "-webkit-text-fill-color": "transparent", "text-decoration": "none"
      };
      for (const name in look) element.style.setProperty(name, look[name], "important");
      return number;
    }
    const result = {
      links: links.map(({ parts, place, url }) => ({ boxes: parts.map(color), place: color(place), url })),
      headings: headings.map(heading => ({
        box: color(heading), level: Number(heading.tagName[1]),
        title: (titles[heading.id] ?? heading.textContent).replace(/\\s+/g, " ").trim()
      })),
      tables: tables.map(table => ({
        header: color(table.tHead.rows[0].cells[0]), lastRow: color(Array.from(table.tBodies[0].rows).at(-1).cells[0])
      })),
      page: null, ruler: null
    };
    const helpers = [];
    if (numbers.size) {
      const sheet = document.createElement("style");
      sheet.textContent = "*, *::before, *::after { visibility: hidden !important; transition: none !important; }";
      document.head.append(sheet);
      helpers.push(sheet);
    }
    if (tables.length) {
      const ruler = document.createElement("div");
      ruler.style.cssText = "all: initial; position: absolute; top: 0; left: 0; width: 50px; height: 1px;";
      document.documentElement.append(ruler);
      helpers.push(ruler);
      result.ruler = color(ruler);
      result.page = color(document.documentElement);
    }
    globalThis.pdfLayout = { tables, styles, helpers };
    return result;
    """

    /// Takes every color away again.
    static let clear = """
    const { styles, helpers } = globalThis.pdfLayout;
    helpers.forEach(helper => helper.remove());
    for (const [element, style] of styles) {
      if (style === null) element.removeAttribute("style");
      else element.setAttribute("style", style);
    }
    """
}

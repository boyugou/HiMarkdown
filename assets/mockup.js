/* Hi Markdown — interactive hero mockup.
 *
 * Progressive enhancement, not a requirement. The hero illustration in
 * index.html is a complete, readable static document on its own: the sample
 * text renders in the middle pane and the outline on the right is a list of
 * plain buttons. With JavaScript disabled the widget simply stays that way —
 * one example document, scrollable by the native scrollbar, with an inert
 * outline. This script layers interaction on top:
 *
 *   - Click (or keyboard-activate) an outline entry to scroll the document
 *     pane to the matching heading.
 *   - Scrollspy: as the pane is scrolled, the outline highlights whichever
 *     heading is currently at the top of the viewport.
 *   - Arrow keys move focus between outline entries.
 *
 * Everything is self-contained, dependency-free, and mirrors the real app
 * layout: open-files list on the left, document in the middle, outline
 * inspector on the right. Motion honors prefers-reduced-motion.
 */
(function () {
  "use strict";

  function init() {
    var demo = document.querySelector(".editor-demo");
    if (!demo) return;

    var pane = demo.querySelector(".mini-doc");
    var list = demo.querySelector(".outline-list");
    var entries = Array.prototype.slice.call(
      demo.querySelectorAll(".outline-entry")
    );
    if (!pane || !list || !entries.length) return;

    var targets = entries.map(function (btn) {
      return document.getElementById(btn.getAttribute("data-target"));
    });
    // Bail out to the static illustration if the markup and script disagree.
    for (var t = 0; t < targets.length; t++) {
      if (!targets[t]) return;
    }

    demo.classList.add("is-interactive");

    var reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
    var activeIndex = -1;

    function setActive(idx) {
      if (idx === activeIndex) return;
      activeIndex = idx;
      for (var i = 0; i < entries.length; i++) {
        if (i === idx) entries[i].setAttribute("aria-current", "true");
        else entries[i].removeAttribute("aria-current");
      }
    }

    // While a click-triggered smooth scroll is in flight, suppress the
    // scrollspy so the highlight lands directly on the clicked entry instead
    // of flickering through every section it passes.
    var suppressUntil = 0;

    function scrollToTarget(el) {
      var top = el.offsetTop - 14;
      if (top < 0) top = 0;
      suppressUntil = Date.now() + 700;
      pane.scrollTo({
        top: top,
        behavior: reduceMotion.matches ? "auto" : "smooth"
      });
    }

    entries.forEach(function (btn, idx) {
      btn.addEventListener("click", function () {
        setActive(idx);
        scrollToTarget(targets[idx]);
      });
    });

    // The heading currently at the top: the last one whose top has passed a
    // reading line just below the top edge of the pane.
    function currentIndex() {
      if (pane.scrollTop + pane.clientHeight >= pane.scrollHeight - 2) {
        return targets.length - 1;
      }
      var line = pane.scrollTop + 30;
      var idx = 0;
      for (var i = 0; i < targets.length; i++) {
        if (targets[i].offsetTop <= line) idx = i;
        else break;
      }
      return idx;
    }

    var ticking = false;
    pane.addEventListener(
      "scroll",
      function () {
        if (ticking) return;
        ticking = true;
        window.requestAnimationFrame(function () {
          ticking = false;
          if (Date.now() < suppressUntil) return;
          setActive(currentIndex());
        });
      },
      { passive: true }
    );

    // Roving arrow-key navigation across the outline. Focus only — activation
    // stays on Enter/Space, the native button behavior.
    list.addEventListener("keydown", function (e) {
      if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
      var i = entries.indexOf(document.activeElement);
      if (i === -1) return;
      e.preventDefault();
      var next = e.key === "ArrowDown" ? i + 1 : i - 1;
      if (next < 0) next = 0;
      if (next >= entries.length) next = entries.length - 1;
      entries[next].focus();
    });

    setActive(currentIndex());
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();

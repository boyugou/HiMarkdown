(function () {
  "use strict";

  const menu = document.querySelector(".nav-menu");
  if (!menu) return;
  const summary = menu.querySelector("summary");
  const wide = window.matchMedia("(min-width: 901px)");

  function updateLayout() {
    const hadFocus = menu.contains(document.activeElement);
    menu.classList.toggle("inline", wide.matches);
    menu.open = wide.matches;
    if (hadFocus) (wide.matches ? menu.querySelector("a") : summary).focus();
  }
  updateLayout();
  wide.addEventListener("change", updateLayout);

  document.addEventListener("keydown", function (event) {
    if (event.key === "Escape" && !wide.matches && menu.open) {
      menu.open = false;
      summary.focus();
    }
  });
  document.addEventListener("click", function (event) {
    if (!wide.matches && menu.open && (!menu.contains(event.target) || event.target.closest("a"))) {
      menu.open = false;
    }
  });
  document.addEventListener("focusin", function (event) {
    if (!wide.matches && !menu.contains(event.target)) menu.open = false;
  });
})();

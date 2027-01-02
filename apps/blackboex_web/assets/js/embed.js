/**
 * @file Shows a form or a chat of Blackboex inside another site.
 *
 *     <script async src="https://blackboex.example/assets/js/embed.js" data-page="TOKEN"></script>
 *
 * A form appears where the script is. A chat is a button in the corner that opens it. This file runs
 * in pages of other people: it has no imports, leaves nothing in the global scope, and sets styles
 * from code, which also works where the site forbids inline ones.
 */
(() => {
  const script = document.currentScript;
  const token = script?.dataset.page;
  if (!token) return;

  const { origin } = new URL(script.src, document.baseURI);
  const above = "2147483000";

  function frame(page, style) {
    const iframe = document.createElement("iframe");
    iframe.src = origin + page.path;
    iframe.title = page.title;
    iframe.allow = "clipboard-write";
    Object.assign(iframe.style, { border: "0", colorScheme: page.look }, style);
    return iframe;
  }

  function icon(path) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    const line = document.createElementNS("http://www.w3.org/2000/svg", "path");
    const attributes = {
      viewBox: "0 0 24 24",
      width: "26",
      height: "26",
      fill: "none",
      stroke: "currentColor",
      "stroke-width": "1.8",
      "stroke-linecap": "round",
      "stroke-linejoin": "round",
      "aria-hidden": "true",
    };
    for (const name in attributes) svg.setAttribute(name, attributes[name]);
    line.setAttribute("d", path);
    svg.append(line);
    return svg;
  }

  function showForm(page) {
    const iframe = frame(page, {
      display: "block",
      width: "100%",
      height: "420px",
      borderRadius: "12px",
    });
    script.after(iframe);

    // The page inside says how tall it is
    window.addEventListener("message", ({ source, origin: from, data }) => {
      if (source !== iframe.contentWindow || from !== origin) return;
      const height = Number(data?.blackboexHeight);
      if (height > 0) iframe.style.height = `${Math.ceil(height)}px`;
    });
  }

  function showChat(page) {
    const closed = icon(
      "M8 10h8M8 14h5M21 12a8 8 0 0 1-8 8H4l1.8-3.2A8 8 0 1 1 21 12Z",
    );
    const opened = icon("m6 9 6 6 6-6");
    const button = document.createElement("button");
    button.type = "button";
    button.append(closed);
    Object.assign(button.style, {
      position: "fixed",
      right: "20px",
      bottom: "20px",
      zIndex: above,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      width: "56px",
      height: "56px",
      padding: "0",
      border: "0",
      borderRadius: "50%",
      background: page.color,
      color: page.look === "light" ? "#fff" : "#17171c",
      cursor: "pointer",
      boxShadow: "0 6px 20px rgba(0, 0, 0, 0.3)",
    });

    let iframe = null;

    function toggle(open) {
      // The chat only loads when somebody wants it
      if (open && !iframe) {
        iframe = frame(page, {
          position: "fixed",
          right: "20px",
          bottom: "88px",
          zIndex: above,
          width: "min(400px, calc(100vw - 40px))",
          height: "min(640px, calc(100vh - 108px))",
          borderRadius: "14px",
          boxShadow: "0 12px 40px rgba(0, 0, 0, 0.35)",
        });
        button.before(iframe);
      }
      if (iframe) iframe.style.display = open ? "block" : "none";
      button.setAttribute("aria-expanded", String(open));
      button.setAttribute("aria-label", open ? "Close the chat" : page.title);
      button.replaceChildren(open ? opened : closed);
    }

    const isOpen = () => button.getAttribute("aria-expanded") === "true";
    button.addEventListener("click", () => toggle(!isOpen()));
    document.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && isOpen()) toggle(false);
    });

    toggle(false);
    document.body.append(button);
  }

  function ready() {
    if (document.readyState !== "loading") return Promise.resolve();
    return new Promise((resolve) =>
      document.addEventListener("DOMContentLoaded", resolve, { once: true }),
    );
  }

  // Without an answer, the page is closed or this site cannot show it: nothing appears,
  // and the console says why to who builds the site
  Promise.all([fetch(`${origin}/embed/${token}`), ready()])
    .then(([response]) => (response.ok ? response.json() : Promise.reject()))
    .then((page) => {
      if (page.kind === "chat") showChat(page);
      if (page.kind === "form") showForm(page);
    })
    .catch(() =>
      console.warn(
        "Blackboex: nothing to show here. Is the page published, and is this site in its list?",
      ),
    );
})();

// Without it, the bundler puts this file inside a module, which a site cannot load as a script
export {};

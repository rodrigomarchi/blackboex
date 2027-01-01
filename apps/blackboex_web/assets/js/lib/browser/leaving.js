/**
 * @file What happens with the work of a person when they leave a screen.
 */
/**
 * Runs something just before the screen goes away: another page of the platform, or the tab closes.
 * @param {() => void} run - Called while the LiveView still receives events.
 * @returns {() => void} Stops listening.
 */
export function beforeLeaving(run) {
  const events = ["phx:page-loading-start", "pagehide"];
  for (const name of events) window.addEventListener(name, run);
  return () => {
    for (const name of events) window.removeEventListener(name, run);
  };
}

const QUESTION = "Your changes are not saved. Leave without them?";

/**
 * Asks before a link, or the browser, leaves a screen with changes that are not saved.
 * @param {() => boolean} unsaved - Tells if there are changes now.
 * @param {(question: string) => boolean} [ask] - Asks the person.
 * @returns {() => void} Stops asking.
 */
export function guardUnsaved(unsaved, ask = (text) => window.confirm(text)) {
  const onClick = (event) => {
    const link = event.target.closest?.("a[href]");
    if (!link || !leavesScreen(link, event) || !unsaved() || ask(QUESTION)) {
      return;
    }

    event.preventDefault();
    event.stopImmediatePropagation();
  };

  const onUnload = (event) => {
    if (unsaved()) event.preventDefault();
  };

  window.addEventListener("click", onClick, true);
  window.addEventListener("beforeunload", onUnload);
  return () => {
    window.removeEventListener("click", onClick, true);
    window.removeEventListener("beforeunload", onUnload);
  };
}

function leavesScreen(link, event) {
  const opensAnother =
    event.metaKey ||
    event.ctrlKey ||
    event.shiftKey ||
    link.target === "_blank";

  return (
    !opensAnother &&
    !link.hasAttribute("download") &&
    link.dataset.phxLink !== "patch" &&
    !link.getAttribute("href").startsWith("#")
  );
}

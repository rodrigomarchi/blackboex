/**
 * @file Questions that the code of the browser asks: a dialog of ours in place of the ones of the browser.
 * It looks as `ui/confirm_dialog.ex`, which the screens use for what the server asks.
 */

const BUTTON =
  "inline-flex h-9 min-w-[5rem] items-center justify-center rounded-md px-3 text-sm font-medium transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2";

const TEMPLATE = `
  <form novalidate>
    <div class="space-y-4 p-6">
      <div>
        <h3 id="ask-title" class="text-lg font-semibold text-foreground"></h3>
        <p id="ask-text" class="mt-1.5 text-sm leading-relaxed text-muted-foreground"></p>
      </div>
      <div data-role="field">
        <label for="ask-value" class="text-sm font-medium"></label>
        <input id="ask-value" type="text" autocomplete="off" aria-describedby="ask-error"
          class="mt-1.5 flex h-10 w-full rounded-md border border-input bg-background px-3 py-2 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring" />
        <p id="ask-error" role="alert" class="mt-1.5 text-sm text-destructive"></p>
      </div>
    </div>
    <div class="flex items-center justify-end gap-2 rounded-b-xl border-t bg-muted/30 px-6 py-3">
      <button type="button" data-role="cancel" class="${BUTTON} border border-input bg-background hover:bg-accent hover:text-accent-foreground">Cancel</button>
      <button type="submit" data-role="accept" class="${BUTTON}"></button>
    </div>
  </form>`;

/**
 * Asks a question of yes or no.
 * @param {{title: string, text: string, accept: string}} question - What it says, and the button that says yes.
 * @returns {Promise<boolean>} True for yes. Escape and Cancel are no.
 */
export function askYesNo(question) {
  return open(question, false, () => ({ value: true }));
}

/**
 * Asks for one line of text.
 * @param {object} question - What it says.
 * @param {string} question.title - The title of the dialog.
 * @param {string} question.label - The name of the field.
 * @param {string} question.accept - The button that sends the text.
 * @param {string} [question.placeholder] - An example of the text.
 * @param {(text: string) => {value: string} | {error: string}} question.read - Reads the text, or says what is wrong.
 * @returns {Promise<string | null>} What `read` gives, or null when the person gives up.
 */
export function askText(question) {
  return open(question, null, question.read);
}

function open({ title, text, accept, label, placeholder }, givenUp, read) {
  const dialog = document.createElement("dialog");
  dialog.id = "ask";
  dialog.className =
    "m-auto w-full max-w-md rounded-xl border bg-card text-card-foreground shadow-2xl backdrop:bg-black/50 backdrop:backdrop-blur-sm";
  dialog.setAttribute("aria-labelledby", "ask-title");
  dialog.innerHTML = TEMPLATE;
  const find = (selector) => dialog.querySelector(selector);

  find("#ask-title").textContent = title;
  if (text) {
    dialog.setAttribute("aria-describedby", "ask-text");
    find("#ask-text").textContent = text;
  } else {
    find("#ask-text").remove();
  }

  const button = find("[data-role=accept]");
  button.textContent = accept;
  const input = find("#ask-value");
  if (label) {
    find("label").textContent = label;
    input.placeholder = placeholder || "";
    button.classList.add(
      "bg-primary",
      "text-primary-foreground",
      "hover:bg-primary/90",
    );
  } else {
    find("[data-role=field]").remove();
    dialog.setAttribute("role", "alertdialog");
    button.classList.add(
      "bg-destructive",
      "text-destructive-foreground",
      "hover:bg-destructive/90",
    );
  }

  return new Promise((resolve) => {
    // The event of closing comes later, when the person may already be doing something else
    const finish = (answer) => {
      resolve(answer);
      dialog.close();
      dialog.remove();
    };
    find("form").addEventListener("submit", (event) => {
      event.preventDefault();
      const { value, error } = read(input.value.trim());
      if (error) {
        find("#ask-error").textContent = error;
        input.setAttribute("aria-invalid", "true");
        input.focus();
        return;
      }
      finish(value);
    });
    find("[data-role=cancel]").addEventListener("click", () => finish(givenUp));
    // The keys of the screen behind do not work while somebody answers
    dialog.addEventListener("keydown", (event) => event.stopPropagation());
    dialog.addEventListener("cancel", (event) => {
      event.preventDefault();
      finish(givenUp);
    });

    document.body.append(dialog);
    dialog.showModal();
    (label ? input : find("[data-role=cancel]")).focus();
  });
}

const WEB = ["http:", "https:"];

/**
 * Reads an address that a person typed. Without `https://` it is a site, as in the bar of the browser.
 * @param {string} text - What the person typed.
 * @param {string[]} [schemes] - The kinds of address that are right here.
 * @returns {{value: string} | {error: string}} The address, or what is wrong with it.
 */
export function readAddress(text, schemes = WEB) {
  if (!text) return { error: "Write an address." };
  if (/^[/#]/.test(text) && !text.startsWith("//")) return { value: text };

  const hasScheme =
    /^[a-z][a-z0-9+.-]*:\/\//i.test(text) ||
    /^(mailto|tel|data|javascript|vbscript|blob):/i.test(text);
  const address = hasScheme ? text : `https://${text.replace(/^\/\//, "")}`;
  const url = URL.canParse(address) && new URL(address);
  return url && schemes.includes(url.protocol) && !/\s/.test(text)
    ? { value: address }
    : { error: "This is not an address, such as https://example.com." };
}

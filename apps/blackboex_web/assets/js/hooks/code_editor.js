/**
 * @file LiveView hook that mounts CodeMirror for generic code editor fields.
 */
/**
 * @typedef {object} LiveViewHook
 * @property {HTMLElement} el
 * @property {(event: string, payload: object, callback?: Function) => void} pushEvent
 * @property {(event: string, callback: Function) => void} handleEvent
 */
import { EditorState } from "@codemirror/state";
import { EditorView, keymap } from "@codemirror/view";
import { buildExtensions } from "../lib/codemirror_setup";
import {
  buildCodeEditorOptions,
  buildSaveKeys,
  buildTextSync,
  syncCodeMirrorDocument,
} from "../lib/editor/code_editor";

/**
 * Mounts a CodeMirror editor from `data-*` attributes and optionally pushes
 * `{value}` or `{field, value}` to LiveView on blur when `data-event` is set. With `data-save-event`
 * the text also goes while the person types, so the screen knows at once that it is not saved.
 */
const CodeEditor = {
  mounted() {
    const options = buildCodeEditorOptions(this.el);
    const sends = !options.readOnly && options.eventName;
    this.sync = sends ? buildTextSync(this, options) : null;
    const onBlur = sends ? (_event, view) => this.sync.send(view) : null;

    const extensions = [
      keymap.of(buildSaveKeys(this, this.sync?.send, options.saveEvent)),
      ...buildExtensions({ ...options, onBlur }),
    ];

    if (sends && options.saveEvent) {
      extensions.push(
        EditorView.updateListener.of((update) => {
          if (update.docChanged && !this.receiving)
            this.sync.typed(update.view);
        }),
      );
    }

    const state = EditorState.create({
      doc: options.initialValue,
      extensions,
    });

    this.view = new EditorView({ state, parent: this.el });
  },

  updated() {
    const value = this.el.dataset.value;
    this.receiving = true;
    syncCodeMirrorDocument(
      this.view,
      this.sync ? this.sync.incoming(value) : value,
    );
    this.receiving = false;
  },

  destroyed() {
    this.sync?.stop();
    if (this.view) {
      this.view.destroy();
      this.view = null;
    }
  },
};

/**
 * Generic CodeMirror hook registered as `CodeEditor`.
 */
export default CodeEditor;

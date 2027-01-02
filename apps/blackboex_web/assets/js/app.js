/**
 * @file Main Phoenix LiveView browser entrypoint and hook registry.
 *
 * Owns the public web LiveSocket, combines colocated hooks, eager global hooks,
 * and lazy editor hooks, then installs app-wide browser event
 * adapters for topbar progress, clipboard copy, file download, and dev reload.
 */
import "phoenix_html";
import { Socket } from "phoenix";
import { LiveSocket } from "phoenix_live_view";
import { hooks as colocatedHooks } from "phoenix-colocated/blackboex_web";
import topbar from "../vendor/topbar";

import ChatAutoScroll from "./hooks/global/chat_auto_scroll_hook";
import ChatComposer from "./hooks/global/chat_composer_hook";
import EditorAutoScroll from "./hooks/global/editor_auto_scroll_hook";
import EmptyFiles from "./hooks/global/empty_files_hook";
import FlashTimeout from "./hooks/global/flash_timeout_hook";
import FormAnswer from "./hooks/global/form_answer_hook";
import FrameHeight from "./hooks/global/frame_height_hook";
import KeyboardShortcuts from "./hooks/global/keyboard_shortcuts_hook";
import UnsavedGuard from "./hooks/global/unsaved_guard_hook";
import LocalTime from "./hooks/global/local_time_hook";
import ResizablePanels from "./hooks/resizable_panels";
import TreeDnD from "./hooks/tree_dnd";
import { installClipboardHandler } from "./lib/browser/clipboard";
import { installDownloadFileHandler } from "./lib/browser/download_file";
import { lazyHook } from "./lib/bootstrap/lazy_hook";
import { buildLiveSocket } from "./lib/bootstrap/live_socket";
import { installTopbar } from "./lib/bootstrap/topbar";

const hooks = {
  ...colocatedHooks,
  CodeEditor: lazyHook(() => import("./hooks/code_editor")),
  DrawflowEditor: lazyHook(() => import("./hooks/drawflow_editor")),
  KeyboardShortcuts,
  ChatAutoScroll,
  ChatComposer,
  EditorAutoScroll,
  EmptyFiles,
  FlashTimeout,
  FormAnswer,
  FrameHeight,
  LocalTime,
  UnsavedGuard,
  MarkdownDiagrams: lazyHook(() => import("./hooks/markdown_diagrams")),
  PlaygroundEditor: lazyHook(() => import("./hooks/playground_editor")),
  ResizablePanels,
  TreeDnD,
  TiptapEditor: lazyHook(() => import("./hooks/tiptap_editor")),
};

const liveSocket = buildLiveSocket(LiveSocket, Socket, hooks);

installTopbar(topbar, window, {
  barColors: { 0: "#29d" },
  shadowColor: "rgba(0, 0, 0, .3)",
});
installClipboardHandler(window);
installDownloadFileHandler(window);

liveSocket.connect();
window.liveSocket = liveSocket;

if (process.env.NODE_ENV === "development") {
  window.addEventListener(
    "phx:live_reload:attached",
    ({ detail: reloader }) => {
      reloader.enableServerLogs();

      let keyDown;
      window.addEventListener("keydown", (event) => (keyDown = event.key));
      window.addEventListener("keyup", (_event) => (keyDown = null));
      window.addEventListener(
        "click",
        (event) => {
          if (keyDown === "c") {
            event.preventDefault();
            event.stopImmediatePropagation();
            reloader.openEditorAtCaller(event.target);
          } else if (keyDown === "d") {
            event.preventDefault();
            event.stopImmediatePropagation();
            reloader.openEditorAtDef(event.target);
          }
        },
        true,
      );

      window.liveReloader = reloader;
    },
  );
}

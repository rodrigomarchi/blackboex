defmodule BlackboexWeb.Components.Editor.FileEditor do
  @moduledoc """
  A file of an API: to write (`editable`), or only to read, also while the AI writes it
  (`live_content`).

  Sends `edit_file` with `field` (the path) and `value`, `save_code`, `discard_code`,
  `toggle_preview`, `toggle_changes`, `copy_file` and `download_file`.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Editor.CodeViewer, only: [code_viewer: 1]
  import BlackboexWeb.Components.Editor.SaveIndicator
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.Markdown
  import BlackboexWeb.Components.Shared.TextDiff

  attr :file, :map, default: nil
  attr :content, :string, default: nil, doc: "the text with the changes that are not saved yet"
  attr :live_content, :string, default: nil
  attr :streaming, :boolean, default: false
  attr :editable, :boolean, default: false
  attr :unsaved, :boolean, default: false, doc: "if any file has changes"
  attr :saving, :boolean, default: false
  attr :errors, :list, default: [], doc: "why the code does not compile"
  attr :preview, :boolean, default: true, doc: "shows a Markdown file as a page"

  attr :changes, :list,
    default: nil,
    doc: "lines for `<.text_diff>`, when someone has to decide about a new text of this file"

  attr :show_changes, :boolean, default: true, doc: "shows `changes`, and not the whole new file"
  attr :note, :string, default: nil
  attr :class, :string, default: nil

  @spec file_editor(map()) :: Phoenix.LiveView.Rendered.t()
  def file_editor(assigns) do
    markdown? = assigns.file != nil and String.ends_with?(assigns.file.path, ".md")
    text = assigns.live_content || assigns.content || (assigns.file && assigns.file.content) || ""
    assigns = assign(assigns, text: text, markdown?: markdown?)

    ~H"""
    <div class={["flex flex-col h-full bg-editor-bg", @class]}>
      <%= if @file do %>
        <div class="flex items-center gap-2 h-10 px-3 border-b border-white/10 shrink-0">
          <span class="text-2xs text-white/60 font-mono truncate">{@file.path}</span>
          <span
            :if={@streaming}
            class="flex items-center gap-1 text-2xs text-accent-amber/80"
          >
            <span class="inline-block w-1.5 h-1.5 rounded-full bg-warning animate-pulse"></span>
            generating
          </span>
          <span
            :if={Map.get(@file, :read_only, false)}
            class="flex items-center gap-1 text-2xs text-muted-foreground"
          >
            <.icon name="hero-lock-closed" class="size-2.5" /> generated
          </span>
          <.save_indicator :if={@unsaved or @saving} status={if @saving, do: :saving, else: :unsaved} />
          <div class="ml-auto flex items-center gap-1">
            <.button
              :if={@changes}
              type="button"
              variant="ghost"
              size="compact"
              phx-click="toggle_changes"
            >
              <.icon
                name={
                  if @show_changes, do: "hero-document-text-mini", else: "hero-arrows-right-left-mini"
                }
                class="mr-1 size-3.5"
              />{if @show_changes, do: "Whole file", else: "Changes"}
            </.button>
            <.button
              :if={@markdown? and @editable}
              type="button"
              variant="ghost"
              size="compact"
              phx-click="toggle_preview"
            >
              <.icon
                name={if @preview, do: "hero-pencil-square-mini", else: "hero-eye-mini"}
                class="mr-1 size-3.5"
              />{if @preview, do: "Edit", else: "Preview"}
            </.button>
            <.button
              type="button"
              variant="ghost"
              size="icon-sm"
              phx-click="copy_file"
              title="Copy to clipboard"
              aria-label="Copy to clipboard"
            >
              <.icon name="hero-clipboard-document" class="size-3.5" />
            </.button>
            <.button
              type="button"
              variant="ghost"
              size="icon-sm"
              phx-click="download_file"
              title="Download file"
              aria-label="Download file"
            >
              <.icon name="hero-arrow-down-tray" class="size-3.5" />
            </.button>
            <%= if @editable do %>
              <.button
                :if={@unsaved}
                type="button"
                variant="ghost"
                size="compact"
                phx-click="discard_code"
                disabled={@saving}
              >
                <.icon name="hero-arrow-uturn-left-mini" class="mr-1 size-3.5" />Discard
              </.button>
              <.button
                type="button"
                variant="primary"
                size="compact"
                phx-click="save_code"
                disabled={@saving}
                title="Compiles, tests and saves (Ctrl+S)"
              >
                <.icon
                  name={if @saving, do: "hero-arrow-path-mini", else: "hero-check-mini"}
                  class={"mr-1 size-3.5 #{if @saving, do: "animate-spin"}"}
                />{if @saving, do: "Testing…", else: "Save"}
              </.button>
            <% end %>
          </div>
        </div>
        <div class="flex-1 min-h-0 relative" id="editor-scroll-region" phx-hook="EditorAutoScroll">
          <%= cond do %>
            <% @changes && @show_changes -> %>
              <.text_diff
                lines={@changes}
                class="absolute inset-0 overflow-y-auto rounded-none border-0"
              />
            <% @markdown? and (@preview or not @editable) -> %>
              <div class="absolute inset-0 overflow-y-auto p-6">
                <.markdown content={@text} class="prose prose-sm prose-invert max-w-none" />
              </div>
            <% @editable -> %>
              <.code_editor_field
                id={"api-file-" <> String.replace(@file.path, ~r/[^\w]+/, "-")}
                value={@text}
                language={if @markdown?, do: "markdown", else: "elixir"}
                readonly={false}
                minimal={false}
                event="edit_file"
                field={@file.path}
                save_event="save_code"
                max_height="h-full"
                class="absolute inset-0 rounded-none border-0"
              />
            <% true -> %>
              <.code_viewer code={@text} class="absolute inset-0" />
          <% end %>
        </div>
        <div
          :if={@errors != []}
          role="alert"
          class="max-h-48 shrink-0 overflow-y-auto border-t border-destructive/40 bg-destructive/10 px-3 py-2 text-xs"
        >
          <p class="flex items-center gap-1.5 font-semibold text-destructive">
            <.icon name="hero-exclamation-triangle-mini" class="size-4" />
            Not saved: the code does not compile
          </p>
          <pre
            :for={error <- @errors}
            class="mt-1 whitespace-pre-wrap font-mono text-white/80"
          >{error}</pre>
        </div>
        <p
          :if={@note && @editable}
          class="flex shrink-0 items-center gap-1.5 border-t border-white/10 px-3 py-1.5 text-2xs text-white/60"
        >
          <.icon name="hero-signal-mini" class="size-3.5 text-accent-emerald" /> {@note}
        </p>
      <% else %>
        <div class="flex items-center justify-center h-full text-sm text-white/30">
          Select a file
        </div>
      <% end %>
    </div>
    """
  end
end

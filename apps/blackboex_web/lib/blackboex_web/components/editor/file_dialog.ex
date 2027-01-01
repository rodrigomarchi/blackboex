defmodule BlackboexWeb.Components.Editor.FileDialog do
  @moduledoc """
  Asks the name of a file of an API, new or not, and shows where it goes.

  Sends `change_file` (with `name`, or with `field` and `value` for the kind), `save_file` and
  `close_file`.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput

  @kinds [
    {:source, "Code", "hero-code-bracket"},
    {:test, "Tests", "hero-beaker"},
    {:doc, "Document", "hero-document-text"}
  ]

  attr :dialog, :map,
    required: true,
    doc: "`%{renames: path | nil, kind: kind, name: name, path: path | nil, error: text | nil}`"

  @spec file_dialog(map()) :: Phoenix.LiveView.Rendered.t()
  def file_dialog(assigns) do
    assigns = assign(assigns, :kinds, @kinds)

    ~H"""
    <.modal
      show
      on_close="close_file"
      title={if @dialog.renames, do: "Rename #{Path.basename(@dialog.renames)}", else: "New file"}
    >
      <div id="file-dialog" class="space-y-5">
        <div :if={!@dialog.renames} class="space-y-2">
          <.choice_tiles
            options={@kinds}
            selected={@dialog.kind}
            event="change_file"
            field="kind"
            label="Kind of file"
            cols="3"
          />
          <p class="text-muted-description">{about(@dialog.kind)}</p>
        </div>
        <form id="file-form" phx-change="change_file" phx-submit="save_file" class="space-y-5">
          <div>
            <.field_label for="file-name">Name</.field_label>
            <.inline_input
              id="file-name"
              name="name"
              value={@dialog.name}
              placeholder={example(@dialog)}
              autocomplete="off"
              phx-mounted={JS.focus()}
            />
            <p :if={@dialog.error} class="mt-1.5 text-xs text-destructive" role="alert">
              {@dialog.error}
            </p>
            <p
              :if={!@dialog.error && @dialog.path}
              class="mt-1.5 flex items-center gap-1.5 font-mono text-xs text-muted-foreground"
            >
              <.icon name="hero-folder-open-mini" class="size-3.5 text-accent-amber" /> {@dialog.path}
            </p>
          </div>
          <p :if={@dialog.renames} class="text-muted-description">
            The name of the module inside it does not change.
          </p>
          <div class="flex justify-end gap-2">
            <.button type="button" variant="outline" phx-click="close_file">Cancel</.button>
            <.button type="submit" variant="primary">
              {if @dialog.renames, do: "Rename", else: "Create file"}
            </.button>
          </div>
        </form>
      </div>
    </.modal>
    """
  end

  defp about(:source), do: "A module that the handler and the other files call."
  defp about(:test), do: "Checks that run each time that you save."
  defp about(:doc), do: "A text about the API, in Markdown."

  defp example(%{kind: :doc}), do: "How to call"
  defp example(_dialog), do: "Prices"
end

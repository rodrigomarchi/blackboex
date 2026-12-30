defmodule BlackboexWeb.Components.FlowEditor.HttpBody do
  @moduledoc """
  What an HTTP step sends: a text, one file, or a form with fields and files. Events:
  `update_node_data`, `body_parts` with `parts`, `add_body_part` and `remove_body_part` with `index`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput

  @types [
    {"text", "Text or JSON", "hero-code-bracket"},
    {"file", "A file", "hero-paper-clip"},
    {"form", "Form", "hero-queue-list"}
  ]

  attr :data, :map, required: true
  attr :node_id, :string, required: true

  @spec http_body(map()) :: Phoenix.LiveView.Rendered.t()
  def http_body(assigns) do
    assigns =
      assign(assigns,
        type: assigns.data["body_type"] || "text",
        types: @types,
        parts: Enum.with_index(assigns.data["body_parts"] || [])
      )

    ~H"""
    <section class="space-y-3" data-role="http-body">
      <.field_label icon="hero-document-text" icon_color="text-accent-emerald">Body</.field_label>
      <.choice_tiles
        options={@types}
        selected={@type}
        event="update_node_data"
        field="body_type"
        label="What to send"
        cols="3"
      />

      <.code_editor_field
        :if={@type == "text"}
        id={"code-editor-#{@node_id}-body_template"}
        value={@data["body_template"] || ""}
        language="json"
        readonly={false}
        event="update_node_data"
        field="body_template"
        class="w-full rounded-lg"
        height="120px"
        max_height=""
      />

      <div :if={@type == "file"} class="space-y-2">
        <.inline_input
          name="body_file"
          value={@data["body_file"]}
          placeholder="{{input.photo}}"
          aria-label="The file"
          phx-blur="update_node_data"
          phx-value-field="body_file"
          data-testid="flow-prop-body_file"
          class="font-mono text-xs"
        />
        <.hint>The type of the file goes in <code class="font-mono">content-type</code>.</.hint>
      </div>

      <div :if={@type == "form"} class="space-y-2">
        <form
          :if={@parts != []}
          id={"body-parts-#{@node_id}"}
          phx-change="body_parts"
          phx-submit="body_parts"
          class="space-y-2"
        >
          <div :for={{part, index} <- @parts} class="flex items-center gap-1.5" data-role="body-part">
            <.inline_input
              name={"parts[#{index}][name]"}
              value={part["name"]}
              placeholder="name"
              aria-label={"Name of field #{index + 1}"}
              phx-debounce="300"
              class="w-28 text-xs"
            />
            <.inline_input
              name={"parts[#{index}][value]"}
              value={part["value"]}
              placeholder="{{input.photo}}"
              aria-label={"Value of field #{index + 1}"}
              phx-debounce="300"
              class="min-w-0 flex-1 font-mono text-xs"
            />
            <.button
              type="button"
              variant="ghost-muted"
              size="icon-sm"
              phx-click="remove_body_part"
              phx-value-index={index}
              title="Remove"
              aria-label={"Remove field #{index + 1}"}
            >
              <.icon name="hero-x-mark" class="size-4" />
            </.button>
          </div>
        </form>
        <.button type="button" variant="outline" size="compact" phx-click="add_body_part">
          <.icon name="hero-plus" class="size-3.5" /> Add field
        </.button>
        <.hint>A value that is a file goes as a file. The others go as text.</.hint>
      </div>
    </section>
    """
  end
end

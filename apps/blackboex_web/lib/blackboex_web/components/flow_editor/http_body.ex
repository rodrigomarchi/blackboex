defmodule BlackboexWeb.Components.FlowEditor.HttpBody do
  @moduledoc """
  What an HTTP step sends: the headers, and a text, one file, or a form with fields and files.

  Events: `update_node_data`, and for `body_part` and `header`: `change_body_part` with `rows`,
  `add_body_part` and `remove_body_part` with `index`.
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
        parts: Enum.map(assigns.data["body_parts"] || [], &{&1["name"], &1["value"]})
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
        <.name_values
          id={"body-parts-#{@node_id}"}
          rows={@parts}
          event="body_part"
          thing="field"
          placeholder="{{input.photo}}"
        />
        <.hint>A value that is a file goes as a file. The others go as text.</.hint>
      </div>
    </section>
    """
  end

  attr :headers, :map, required: true
  attr :node_id, :string, required: true

  @spec http_headers(map()) :: Phoenix.LiveView.Rendered.t()
  def http_headers(assigns) do
    ~H"""
    <section class="space-y-2" data-role="http-headers">
      <.field_label icon="hero-bars-3-bottom-left" icon_color="text-accent-sky">Headers</.field_label>
      <.name_values
        id={"headers-#{@node_id}"}
        rows={Enum.sort(@headers)}
        event="header"
        thing="header"
        placeholder="{{input.language}}"
      />
    </section>
    """
  end

  attr :id, :string, required: true
  attr :rows, :list, required: true, doc: "`{name, value}`"
  attr :event, :string, required: true
  attr :thing, :string, required: true, doc: "what a row is, for the texts"
  attr :placeholder, :string, required: true

  # The change goes when the person leaves the field: a header changes its place with its name
  defp name_values(assigns) do
    ~H"""
    <form
      :if={@rows != []}
      id={@id}
      phx-change={"change_#{@event}"}
      phx-submit={"change_#{@event}"}
      class="space-y-2"
    >
      <div
        :for={{{name, value}, index} <- Enum.with_index(@rows)}
        class="flex items-center gap-1.5"
        data-role={@event}
      >
        <.inline_input
          name={"rows[#{index}][name]"}
          value={name}
          placeholder="name"
          aria-label={"Name of #{@thing} #{index + 1}"}
          phx-debounce="blur"
          phx-mounted={name == "" && JS.focus()}
          class="w-28 text-xs"
        />
        <.inline_input
          name={"rows[#{index}][value]"}
          value={value}
          placeholder={@placeholder}
          aria-label={"Value of #{@thing} #{index + 1}"}
          phx-debounce="blur"
          class="min-w-0 flex-1 font-mono text-xs"
        />
        <.button
          type="button"
          variant="ghost-muted"
          size="icon-sm"
          phx-click={"remove_#{@event}"}
          phx-value-index={index}
          title="Remove"
          aria-label={"Remove #{@thing} #{index + 1}"}
        >
          <.icon name="hero-x-mark" class="size-4" />
        </.button>
      </div>
    </form>
    <.button type="button" variant="outline" size="compact" phx-click={"add_#{@event}"}>
      <.icon name="hero-plus" class="size-3.5" /> Add {@thing}
    </.button>
    """
  end
end

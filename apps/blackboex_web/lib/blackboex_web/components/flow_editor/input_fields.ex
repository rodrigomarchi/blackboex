defmodule BlackboexWeb.Components.FlowEditor.InputFields do
  @moduledoc """
  The input of a flow as fields, or as JSON when its Start step has none. Inside a form, and with
  the state and the events of `BlackboexWeb.FlowInput`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ValueField

  attr :id, :string, required: true
  attr :input, :map, required: true, doc: "the assign `flow_input`"
  attr :uploads, :map, default: %{}

  @spec input_fields(map()) :: Phoenix.LiveView.Rendered.t()
  def input_fields(%{input: %{fields: []}} = assigns) do
    ~H"""
    <div class="space-y-2">
      <.code_editor_field
        id={"#{@id}-json"}
        value={@input.json}
        readonly={false}
        event="flow_input_json"
        height="180px"
        max_height=""
        class="w-full rounded-lg"
      />
      <.hint :if={@input.error} tone="error">{@input.error}</.hint>
      <.hint>This flow takes any JSON. With fields in its Start step, they are here to fill.</.hint>
    </div>
    """
  end

  def input_fields(assigns) do
    ~H"""
    <div class="space-y-5">
      <.value_field
        :for={field <- @input.fields}
        id={"#{@id}-#{String.replace(field.name, ".", "-")}"}
        name={"answers[#{field.name}]"}
        type={field.type}
        label={field.label}
        help={if field.type == "list", do: "One in each line"}
        value={@input.values[field.name]}
        options={field.options}
        required={field.required}
        error={@input.errors[field.name]}
        upload={field.max_files > 0 && @uploads[field.name]}
        on_remove="flow_input_file"
        pills
      />
      <div :if={@input.others != %{}} class="flex items-center gap-2" data-role="other-input">
        <.hint class="flex-1">
          It also has {@input.others |> Map.keys() |> Enum.join(", ")}, and the Start step does not
          ask for that.
        </.hint>
        <.button type="button" variant="outline" size="compact" phx-click="flow_input_others">
          Take out
        </.button>
      </div>
    </div>
    """
  end
end

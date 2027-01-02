defmodule BlackboexWeb.FlowLive.Components.SchemaBuilder do
  @moduledoc """
  Reusable visual schema builder component for flow node properties.

  Each field has its name and its type, and a list or a group has fields inside, up to 3 levels deep.
  Used in Start (what comes in, and the variables), End (what goes out) and AI (the answer).

  `rules` is false where the flow does not check them: the variables and the answer of the End step.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineSelect

  import BlackboexWeb.FlowLive.Components.SchemaBuilder.FieldComponents

  alias Blackboex.Flows.SchemaUtils
  alias BlackboexWeb.FlowLive.Components.SchemaBuilder.FieldComponents

  # Re-export constants so callers that do `import SchemaBuilder` still work.
  @doc false
  defdelegate type_options(initial_value?), to: FieldComponents

  @doc false
  defdelegate item_type_options, to: FieldComponents

  @doc false
  defdelegate max_depth, to: FieldComponents

  # ── Main component ──

  attr :schema_id, :string, required: true
  attr :fields, :list, default: []
  attr :rules, :boolean, default: true, doc: "if a field can be required and have rules"
  attr :show_initial_value, :boolean, default: false
  attr :label, :string, default: "Fields"

  @doc "Renders a schema builder with a list of fields and an 'Add Field' button."
  @spec schema_builder(map()) :: Phoenix.LiveView.Rendered.t()
  def schema_builder(assigns) do
    assigns = assign(assigns, :fields, assigns.fields || [])

    ~H"""
    <div class="space-y-2">
      <div class="flex items-center justify-between">
        <.field_label class="mb-0">{@label}</.field_label>
        <.add_field schema_id={@schema_id} path="" />
      </div>

      <p
        :if={@fields == []}
        class="rounded-lg border border-dashed py-3 text-center text-muted-caption"
      >
        No fields yet
      </p>

      <.schema_field_row
        :for={{field, index} <- Enum.with_index(@fields)}
        field={field}
        index={index}
        schema_id={@schema_id}
        path=""
        depth={0}
        rules={@rules}
        show_initial_value={@show_initial_value}
      />
    </div>
    """
  end

  # ── Response mapping component ──

  attr :mapping, :list, default: []
  attr :response_schema, :list, default: []
  attr :state_variables, :list, default: []

  @doc "Renders response field → state variable mapping dropdowns."
  @spec response_mapping(map()) :: Phoenix.LiveView.Rendered.t()
  def response_mapping(assigns) do
    assigns = assign(assigns, :mapping, assigns.mapping || [])

    ~H"""
    <div :if={@response_schema != []} class="space-y-2">
      <.field_label class="mb-0">Where each value comes from</.field_label>
      <div :for={field <- @response_schema} class="flex items-center gap-2">
        <span class="w-28 truncate font-mono text-xs">{field["name"]}</span>
        <.icon name="hero-arrow-left-mini" class="size-3.5 shrink-0 text-muted-foreground" />
        <.inline_select
          value={SchemaUtils.find_mapped_variable(@mapping, field["name"])}
          options={[{"Choose a variable", ""} | Enum.map(@state_variables, &{&1, &1})]}
          aria-label={"Variable of #{field["name"]}"}
          phx-change="schema_update_mapping"
          phx-value-response-field={field["name"]}
          class="h-8 min-w-0 flex-1 rounded-md px-2 py-1 text-xs focus-visible:ring-offset-0"
        />
      </div>
    </div>
    """
  end
end

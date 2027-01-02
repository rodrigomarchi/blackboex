defmodule BlackboexWeb.FlowLive.Components.SchemaBuilder.FieldComponents do
  @moduledoc false

  use BlackboexWeb, :html

  import BlackboexWeb.Components.UI.Switch
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.InlineTextarea

  alias Blackboex.Flows.SchemaUtils

  @type_options [
    {"Text", "string"},
    {"Whole number", "integer"},
    {"Number", "float"},
    {"Yes or no", "boolean"},
    {"List", "array"},
    {"Group of fields", "object"},
    {"File", "file"}
  ]

  @item_type_options [
    {"Text", "string"},
    {"Whole number", "integer"},
    {"Number", "float"},
    {"Yes or no", "boolean"},
    {"Group of fields", "object"},
    {"File", "file"}
  ]

  @kinds [{"Images", "image"}, {"PDF", "pdf"}, {"Documents", "document"}]

  @with_rules ~w(string integer float array file)

  @max_depth 3

  @doc "The type of a field as the list of types says it."
  @spec type_label(String.t() | nil) :: String.t() | nil
  for {label, type} <- @type_options, do: def(type_label(unquote(type)), do: unquote(label))
  def type_label(type), do: type

  # ── Type icon helpers ──

  @spec type_icon(String.t() | nil) :: String.t()
  def type_icon("string"), do: "hero-language"
  def type_icon("integer"), do: "hero-hashtag"
  def type_icon("float"), do: "hero-hashtag"
  def type_icon("boolean"), do: "hero-check-circle"
  def type_icon("array"), do: "hero-queue-list"
  def type_icon("object"), do: "hero-cube"
  def type_icon("file"), do: "hero-paper-clip"
  def type_icon(_), do: "hero-question-mark-circle"

  @spec type_color(String.t() | nil) :: String.t()
  def type_color("string"), do: "text-type-string-foreground"
  def type_color("integer"), do: "text-type-number-foreground"
  def type_color("float"), do: "text-type-number-foreground"
  def type_color("boolean"), do: "text-type-boolean-foreground"
  def type_color("array"), do: "text-type-array-foreground"
  def type_color("object"), do: "text-type-object-foreground"
  def type_color("file"), do: "text-accent-emerald"
  def type_color(_), do: "text-muted-foreground"

  # A state variable starts with a value, and nobody can write a file there
  @doc false
  @spec type_options(boolean()) :: [{String.t(), String.t()}]
  def type_options(initial_value?),
    do: Enum.reject(@type_options, &(initial_value? and elem(&1, 1) == "file"))

  @doc false
  @spec item_type_options() :: [{String.t(), String.t()}]
  def item_type_options, do: @item_type_options

  @doc false
  @spec max_depth() :: pos_integer()
  def max_depth, do: @max_depth

  # ── One field ──

  attr :field, :map, required: true
  attr :index, :integer, required: true
  attr :schema_id, :string, required: true
  attr :path, :string, required: true
  attr :depth, :integer, required: true
  attr :rules, :boolean, default: true
  attr :show_initial_value, :boolean, default: false

  @spec schema_field_row(map()) :: Phoenix.LiveView.Rendered.t()
  def schema_field_row(assigns) do
    type = assigns.field["type"] || "string"
    path = SchemaUtils.build_path(assigns.path, assigns.index)

    assigns =
      assign(assigns,
        type: type,
        constraints: assigns.field["constraints"] || %{},
        at: %{"phx-value-schema-id": assigns.schema_id, "phx-value-path": path},
        field_path: path,
        rules_id:
          if(assigns.rules and type in @with_rules, do: rules_id(assigns.schema_id, path)),
        rules_open: SchemaUtils.has_any_constraint?(assigns.field)
      )

    ~H"""
    <div class="flex flex-col gap-2 rounded-lg border bg-card p-2" data-testid="schema-field">
      <div class="flex items-center gap-1.5">
        <.icon name={type_icon(@type)} class={"size-4 shrink-0 #{type_color(@type)}"} />
        <.inline_input
          value={@field["name"] || ""}
          placeholder="name"
          aria-label="Name of the field"
          phx-blur="schema_update_field"
          phx-value-prop="name"
          phx-mounted={@field["name"] in [nil, ""] && JS.focus()}
          class="h-8 min-w-0 flex-1 rounded-md px-2 py-1 font-mono text-xs focus-visible:ring-offset-0"
          {@at}
        />
        <.inline_select
          value={@type}
          options={type_options(@show_initial_value)}
          aria-label="Type"
          phx-change="schema_update_field"
          phx-value-prop="type"
          class="h-8 w-32 shrink-0 rounded-md px-2 py-1 text-xs focus-visible:ring-offset-0"
          {@at}
        />
        <.button
          type="button"
          variant="ghost-muted"
          size="icon-sm"
          phx-click="schema_remove_field"
          aria-label={"Remove #{@field["name"]}"}
          title="Remove"
          class="shrink-0 hover:text-destructive"
          {@at}
        >
          <.icon name="hero-trash-mini" class="size-4" />
        </.button>
      </div>

      <div :if={@rules} class="flex h-6 items-center justify-between pl-5.5 text-xs">
        <div class="flex items-center gap-2 text-muted-foreground">
          <.switch
            checked={@field["required"] == true}
            label="Required"
            phx-click="schema_update_field"
            phx-value-prop="required"
            value={to_string(@field["required"] != true)}
            {@at}
          />
          <span aria-hidden="true">Required</span>
        </div>
        <.button
          :if={@rules_id}
          type="button"
          variant="ghost-muted"
          size="micro"
          phx-click={JS.toggle(to: "##{@rules_id}", display: "grid")}
          aria-controls={@rules_id}
          class={["text-xs", @rules_open && "text-primary"]}
        >
          <.icon name="hero-adjustments-horizontal-mini" class="size-3.5" /> Rules
        </.button>
      </div>

      <.labeled :if={@type == "array"} label="Each item is" class="pl-5.5">
        <.inline_select
          value={@constraints["item_type"]}
          options={item_type_options()}
          aria-label="Each item is"
          phx-change="schema_update_constraint"
          phx-value-prop="item_type"
          class={small()}
          {@at}
        />
      </.labeled>

      <div
        :if={@rules_id}
        id={@rules_id}
        class={["grid grid-cols-2 gap-2 pl-5.5", if(!@rules_open, do: "hidden")]}
      >
        <.rule
          :for={rule <- rules(@type)}
          rule={rule}
          value={@constraints[rule.prop]}
          at={@at}
        />
        <.kinds
          :if={@type == "file" or @constraints["item_type"] == "file"}
          on={@constraints["kinds"] || []}
          at={@at}
        />
      </div>

      <.initial_value :if={@show_initial_value} field={@field} type={@type} at={@at} />

      <.nested_fields
        :if={@type == "object" and @depth < max_depth() - 1}
        title="Fields inside"
        fields={@field["fields"] || []}
        schema_id={@schema_id}
        path={@field_path <> ".fields"}
        depth={@depth + 1}
        rules={@rules}
      />
      <.nested_fields
        :if={@type == "array" and @constraints["item_type"] == "object" and @depth < max_depth() - 1}
        title="Fields of each item"
        fields={@constraints["item_fields"] || []}
        schema_id={@schema_id}
        path={@field_path <> ".constraints.item_fields"}
        depth={@depth + 1}
        rules={@rules}
      />
    </div>
    """
  end

  defp rules_id(schema_id, path), do: "rules-#{schema_id}-#{String.replace(path, ".", "-")}"

  defp small, do: "h-8 rounded-md px-2 py-1 text-xs focus-visible:ring-offset-0"

  # ── Rules ──

  defp rules("string") do
    [
      %{prop: "min_length", label: "Shortest", type: "number", placeholder: "letters"},
      %{prop: "max_length", label: "Longest", type: "number", placeholder: "letters"},
      %{prop: "enum", label: "Only these values", type: "text", placeholder: "small, medium"},
      %{prop: "pattern", label: "Pattern (regex)", type: "text", placeholder: "^[A-Z]{3}$"}
    ]
  end

  defp rules("array") do
    [
      %{prop: "min_items", label: "Fewest items", type: "number", placeholder: nil},
      %{prop: "max_items", label: "Most items", type: "number", placeholder: nil}
    ]
  end

  defp rules(type) when type in ["integer", "float"] do
    [
      %{prop: "min", label: "Smallest", type: "number", placeholder: nil},
      %{prop: "max", label: "Largest", type: "number", placeholder: nil}
    ]
  end

  defp rules(_type), do: []

  attr :rule, :map, required: true
  attr :value, :any, required: true
  attr :at, :map, required: true

  defp rule(assigns) do
    ~H"""
    <.labeled label={@rule.label}>
      <.inline_input
        type={@rule.type}
        step={if @rule.type == "number", do: "any"}
        value={if is_list(@value), do: SchemaUtils.format_enum(@value), else: @value}
        placeholder={@rule.placeholder}
        aria-label={@rule.label}
        phx-blur="schema_update_constraint"
        phx-value-prop={@rule.prop}
        class={small()}
        {@at}
      />
    </.labeled>
    """
  end

  attr :on, :list, required: true
  attr :at, :map, required: true

  defp kinds(assigns) do
    assigns = assign(assigns, :kinds, @kinds)

    ~H"""
    <div
      class="col-span-2 flex flex-wrap items-center gap-1 text-xs"
      role="group"
      aria-label="Which files"
    >
      <span class="text-muted-foreground">Only</span>
      <button
        :for={{label, kind} <- @kinds}
        type="button"
        aria-pressed={to_string(kind in @on)}
        phx-click="schema_update_constraint"
        phx-value-prop="kinds"
        value={kind}
        class={[
          "rounded-full border px-2 py-0.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
          if(kind in @on,
            do: "border-primary bg-primary/10 text-foreground",
            else: "border-border text-muted-foreground hover:text-foreground"
          )
        ]}
        {@at}
      >
        {label}
      </button>
      <span :if={@on == []} class="text-muted-foreground">none chosen, so any file</span>
    </div>
    """
  end

  # ── The first value of a variable ──

  attr :field, :map, required: true
  attr :type, :string, required: true
  attr :at, :map, required: true

  defp initial_value(assigns) do
    ~H"""
    <.labeled label="Starts with" class="pl-5.5">
      <.switch
        :if={@type == "boolean"}
        checked={@field["initial_value"] == true}
        label="Starts with yes"
        phx-click="schema_update_field"
        phx-value-prop="initial_value"
        value={to_string(@field["initial_value"] != true)}
        {@at}
      />
      <.inline_textarea
        :if={@type in ["array", "object"]}
        value={SchemaUtils.format_json_value(@field["initial_value"])}
        rows="2"
        placeholder={if @type == "array", do: "[]", else: "{}"}
        aria-label="Starts with"
        phx-blur="schema_update_field"
        phx-value-prop="initial_value"
        class="rounded-md px-2 py-1 font-mono text-xs focus-visible:ring-offset-0"
        {@at}
      />
      <.inline_input
        :if={@type in ["string", "integer", "float"]}
        type={if @type == "string", do: "text", else: "number"}
        step={if @type == "float", do: "any"}
        value={SchemaUtils.format_initial_value(@field["initial_value"])}
        placeholder="nothing"
        aria-label="Starts with"
        phx-blur="schema_update_field"
        phx-value-prop="initial_value"
        class={small()}
        {@at}
      />
    </.labeled>
    """
  end

  # ── Fields inside of a field ──

  attr :title, :string, required: true
  attr :fields, :list, required: true
  attr :schema_id, :string, required: true
  attr :path, :string, required: true
  attr :depth, :integer, required: true
  attr :rules, :boolean, required: true

  defp nested_fields(assigns) do
    ~H"""
    <div class="space-y-2 border-l-2 border-border pl-2">
      <div class="flex items-center justify-between text-xs text-muted-foreground">
        {@title}
        <.add_field schema_id={@schema_id} path={@path} />
      </div>
      <.schema_field_row
        :for={{field, index} <- Enum.with_index(@fields)}
        field={field}
        index={index}
        schema_id={@schema_id}
        path={@path}
        depth={@depth}
        rules={@rules}
      />
    </div>
    """
  end

  attr :schema_id, :string, required: true
  attr :path, :string, required: true

  @spec add_field(map()) :: Phoenix.LiveView.Rendered.t()
  def add_field(assigns) do
    ~H"""
    <.button
      type="button"
      variant="ghost-muted"
      size="micro"
      phx-click="schema_add_field"
      phx-value-schema-id={@schema_id}
      phx-value-path={@path}
      class="text-xs"
    >
      <.icon name="hero-plus-mini" class="size-3.5" /> Add
    </.button>
    """
  end

  attr :label, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  defp labeled(assigns) do
    ~H"""
    <div class={["space-y-1", @class]}>
      <span class="block text-xs text-muted-foreground" aria-hidden="true">{@label}</span>
      {render_slot(@inner_block)}
    </div>
    """
  end
end

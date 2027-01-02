defmodule BlackboexWeb.FlowLive.EditHelpers do
  @moduledoc """
  Pure helper functions for the flow editor LiveView.
  Contains node type definitions, schema manipulation logic,
  field parsing, and state variable extraction.
  """

  @node_types [
    %{
      type: "start",
      label: "Start",
      subtitle: "Trigger",
      icon: "hero-play",
      color: "#10b981",
      inputs: 0,
      outputs: 1,
      group: "flow"
    },
    %{
      type: "elixir_code",
      label: "Elixir Code",
      subtitle: "Run Elixir code",
      icon: "hero-code-bracket",
      color: "#8b5cf6",
      inputs: 1,
      outputs: 1,
      group: "logic"
    },
    %{
      type: "condition",
      label: "Condition",
      subtitle: "Dynamic branches",
      icon: "hero-arrows-right-left",
      color: "#3b82f6",
      inputs: 1,
      outputs: 2,
      group: "logic"
    },
    %{
      type: "ai",
      label: "AI",
      subtitle: "Ask a model",
      icon: "hero-sparkles",
      color: "#d946ef",
      inputs: 1,
      outputs: 1,
      group: "integration"
    },
    %{
      type: "table",
      label: "Table",
      subtitle: "Read and write rows",
      icon: "hero-table-cells",
      color: "#0d9488",
      inputs: 1,
      outputs: 1,
      group: "integration"
    },
    %{
      type: "knowledge",
      label: "Documents",
      subtitle: "Search for an answer",
      icon: "hero-book-open",
      color: "#d97706",
      inputs: 1,
      outputs: 1,
      group: "integration"
    },
    %{
      type: "approval",
      label: "Approval",
      subtitle: "Ask a person",
      icon: "hero-hand-raised",
      color: "#0ea5e9",
      inputs: 1,
      outputs: 2,
      group: "control"
    },
    %{
      type: "end",
      label: "End",
      subtitle: "Stop flow",
      icon: "hero-stop",
      color: "#6b7280",
      inputs: 1,
      outputs: 0,
      group: "flow"
    },
    %{
      type: "http_request",
      label: "HTTP Request",
      subtitle: "Call API",
      icon: "hero-globe-alt",
      color: "#f97316",
      inputs: 1,
      outputs: 1,
      group: "integration"
    },
    %{
      type: "delay",
      label: "Delay",
      subtitle: "Wait",
      icon: "hero-clock",
      color: "#eab308",
      inputs: 1,
      outputs: 1,
      group: "control"
    },
    %{
      type: "webhook_wait",
      label: "Webhook Wait",
      subtitle: "Pause for event",
      icon: "hero-bell-alert",
      color: "#ec4899",
      inputs: 1,
      outputs: 1,
      group: "control"
    },
    %{
      type: "sub_flow",
      label: "Sub-Flow",
      subtitle: "Nested flow",
      icon: "hero-squares-2x2",
      color: "#6366f1",
      inputs: 1,
      outputs: 1,
      group: "composition"
    },
    %{
      type: "for_each",
      label: "For Each",
      subtitle: "Iterate list",
      icon: "hero-arrow-path-rounded-square",
      color: "#14b8a6",
      inputs: 1,
      outputs: 1,
      group: "composition"
    },
    %{
      type: "fail",
      label: "Fail",
      subtitle: "Error exit",
      icon: "hero-x-circle",
      color: "#ef4444",
      inputs: 1,
      outputs: 0,
      group: "control"
    },
    %{
      type: "debug",
      label: "Debug",
      subtitle: "Inspect data",
      icon: "hero-bug-ant",
      color: "#a855f7",
      inputs: 1,
      outputs: 1,
      group: "logic"
    }
  ]

  @node_type_map Map.new(@node_types, fn n -> {n.type, n} end)

  # Maps synthetic auth form fields to nested auth_config keys
  @auth_field_map %{
    "auth_token" => {"auth_config", "token"},
    "auth_username" => {"auth_config", "username"},
    "auth_password" => {"auth_config", "password"},
    "auth_key_name" => {"auth_config", "key_name"},
    "auth_key_value" => {"auth_config", "key_value"}
  }

  # Maps synthetic undo form fields to nested undo_config keys
  @undo_field_map %{
    "undo_method" => {"undo_config", "method"},
    "undo_url" => {"undo_config", "url"}
  }

  # ── Node type data ─────────────────────────────────────────────────────

  @spec node_types() :: [map()]
  def node_types, do: @node_types

  @spec node_type_map() :: %{String.t() => map()}
  def node_type_map, do: @node_type_map

  # ── Field update helpers ───────────────────────────────────────────────

  @spec apply_field_update(map(), String.t(), any()) :: map()
  def apply_field_update(data, field, value) do
    nested_map = Map.merge(@auth_field_map, @undo_field_map)

    case Map.get(nested_map, field) do
      {parent_key, nested_key} ->
        parent = Map.get(data, parent_key, %{})
        Map.put(data, parent_key, Map.put(parent, nested_key, value))

      nil ->
        Map.put(data, field, coerce_field_value(field, value))
    end
  end

  @spec coerce_field_value(String.t(), any()) :: any()
  def coerce_field_value(field, value) when field in ~w(include_state insert_missing undo),
    do: value == "true"

  def coerce_field_value("branch_labels", value), do: parse_branch_labels(value)

  def coerce_field_value("expected_status", value) do
    value
    |> to_string()
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.map(&String.to_integer/1)
  rescue
    _ -> []
  end

  @number_fields ~w(timeout_ms timeout duration_ms max_retries batch_size
                    max_turns expires_in_hours limit)

  # Without a value, the node uses its default
  def coerce_field_value(field, "") when field in @number_fields, do: nil

  def coerce_field_value(field, value) when field in @number_fields do
    case Integer.parse(to_string(value)) do
      {int, ""} -> int
      _ -> value
    end
  end

  def coerce_field_value(_field, value), do: value

  @doc "The milliseconds of what a person wrote, or nothing for the time that the step has by default."
  @spec duration(String.t(), String.t()) :: pos_integer() | nil
  def duration(amount, unit) do
    with {amount, ""} when amount > 0 <- Float.parse(amount),
         {unit, ""} <- Integer.parse(unit) do
      max(round(amount * unit), 1)
    else
      _nothing -> nil
    end
  end

  defp parse_branch_labels(value) when is_binary(value) do
    value
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.with_index()
    |> Map.new(fn {label, index} -> {to_string(index), label} end)
  end

  defp parse_branch_labels(value), do: value

  # ── Tools of the AI node ───────────────────────────────────────────────

  @doc "Adds the tool, or removes it when it is there."
  @spec toggle_tool([map()] | nil, String.t(), String.t()) :: [map()]
  def toggle_tool(tools, type, id) do
    tools = tools || []

    case Enum.split_with(tools, &(&1["type"] == type and &1["id"] == id)) do
      {[], others} -> others ++ [%{"type" => type, "id" => id, "approval" => false}]
      {_tool, others} -> others
    end
  end

  @doc "Changes if a person must approve each call of the tool."
  @spec toggle_tool_approval([map()] | nil, String.t(), String.t()) :: [map()]
  def toggle_tool_approval(tools, type, id) do
    Enum.map(tools || [], fn
      %{"type" => ^type, "id" => ^id} = tool ->
        Map.put(tool, "approval", tool["approval"] != true)

      tool ->
        tool
    end)
  end

  @doc "Allows something in a table, or not. The last one stays: a tool always does something."
  @spec toggle_tool_action([map()] | nil, String.t(), String.t()) :: [map()]
  def toggle_tool_action(tools, id, action) do
    Enum.map(tools || [], fn tool ->
      if tool["type"] == "table" and tool["id"] == id,
        do: toggle_action(tool, tool["actions"] || ["find"], action),
        else: tool
    end)
  end

  defp toggle_action(tool, [action], action), do: tool

  defp toggle_action(tool, actions, action) do
    actions = if action in actions, do: actions -- [action], else: actions ++ [action]
    Map.put(tool, "actions", actions)
  end

  # ── Schema path helpers ────────────────────────────────────────────────

  @spec apply_at_path(list(), String.t(), (list() -> list())) :: list()
  def apply_at_path(fields, "", update_fn), do: update_fn.(fields)

  def apply_at_path(fields, path, update_fn) do
    segments = String.split(path, ".")
    do_apply_at_path(fields, segments, update_fn)
  end

  defp do_apply_at_path(fields, [], update_fn), do: update_fn.(fields)

  defp do_apply_at_path(fields, [segment | rest], update_fn) when is_list(fields) do
    case Integer.parse(segment) do
      {index, ""} ->
        List.update_at(fields, index, fn field ->
          do_apply_at_path(field, rest, update_fn)
        end)

      _ ->
        fields
    end
  end

  defp do_apply_at_path(%{} = map, [key | rest], update_fn) do
    current = Map.get(map, key, [])
    Map.put(map, key, do_apply_at_path(current, rest, update_fn))
  end

  defp do_apply_at_path(other, _segments, _update_fn), do: other

  @spec split_path(String.t()) :: {String.t(), non_neg_integer()}
  def split_path(path) do
    parts = String.split(path, ".")
    index = parts |> List.last() |> String.to_integer()
    parent = parts |> Enum.drop(-1) |> Enum.join(".")
    {parent, index}
  end

  # ── Field property helpers ─────────────────────────────────────────────

  @spec update_field_prop(map(), String.t(), any()) :: map()
  def update_field_prop(field, prop, value) do
    parsed_value = parse_field_prop(prop, value, field)
    field = Map.put(field, prop, parsed_value)

    if prop == "type" do
      field
      |> Map.put("constraints", default_constraints(parsed_value))
      |> Map.delete("initial_value")
      |> maybe_remove_fields(parsed_value)
    else
      field
    end
  end

  @spec update_field_constraint(map(), String.t(), any()) :: map()
  def update_field_constraint(field, prop, value) do
    constraints = field["constraints"] || %{}
    parsed = parse_constraint_value(prop, value, constraints[prop])

    constraints =
      if parsed == nil or parsed == "" do
        Map.delete(constraints, prop)
      else
        Map.put(constraints, prop, parsed)
      end

    Map.put(field, "constraints", constraints)
  end

  @spec upsert_mapping(list(), String.t(), String.t()) :: list()
  def upsert_mapping(mapping, response_field, "") do
    Enum.reject(mapping, &(&1["response_field"] == response_field))
  end

  def upsert_mapping(mapping, response_field, state_var) do
    entry = %{"response_field" => response_field, "state_variable" => state_var}

    case Enum.find_index(mapping, &(&1["response_field"] == response_field)) do
      nil -> mapping ++ [entry]
      idx -> List.replace_at(mapping, idx, entry)
    end
  end

  defp parse_field_prop("required", "true", _field), do: true
  defp parse_field_prop("required", "false", _field), do: false

  defp parse_field_prop("initial_value", value, %{"type" => "integer"}) do
    case Integer.parse(value) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse_field_prop("initial_value", value, %{"type" => "float"}), do: parse_number(value)

  defp parse_field_prop("initial_value", "true", %{"type" => "boolean"}), do: true
  defp parse_field_prop("initial_value", "false", %{"type" => "boolean"}), do: false

  defp parse_field_prop("initial_value", value, %{"type" => type})
       when type in ["array", "object"] do
    case Jason.decode(value) do
      {:ok, decoded} -> decoded
      _ -> nil
    end
  end

  defp parse_field_prop(_prop, value, _field), do: value

  # Each kind of file turns on and off
  defp parse_constraint_value("kinds", kind, before) do
    before = before || []
    kinds = if kind in before, do: List.delete(before, kind), else: before ++ [kind]
    if kinds != [], do: kinds
  end

  defp parse_constraint_value(prop, value, _before), do: parse_constraint_value(prop, value)

  defp parse_constraint_value(prop, value)
       when prop in ~w(min_length max_length min_items max_items) do
    case Integer.parse(value) do
      {n, ""} -> n
      _ -> nil
    end
  end

  defp parse_constraint_value(prop, value) when prop in ~w(min max), do: parse_number(value)

  defp parse_constraint_value("enum", value) when is_binary(value) do
    value
    |> String.split(",")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
  end

  defp parse_constraint_value(_prop, value), do: value

  # 5 stays 5, and not 5.0
  defp parse_number(value) do
    with :error <- whole(Integer.parse(value)), :error <- whole(Float.parse(value)), do: nil
  end

  defp whole({number, ""}), do: number
  defp whole(_rest), do: :error

  defp default_constraints("array"), do: %{"item_type" => "string"}
  defp default_constraints(_), do: %{}

  defp maybe_remove_fields(field, type)
       when type in ~w(string integer float boolean array file) do
    Map.delete(field, "fields")
  end

  defp maybe_remove_fields(field, _type), do: field

  # ── State variable helpers ─────────────────────────────────────────────

  # Where each step writes what it made, when nobody chose another name
  @written %{
    "ai" => {"state_key", "ai"},
    "table" => {"state_key", "table"},
    "knowledge" => {"state_key", "knowledge"},
    "debug" => {"state_key", "debug"},
    "for_each" => {"accumulator", "results"},
    "approval" => {nil, "approval"}
  }

  @doc "The variables of a flow: the ones of its Start step, and the ones that the steps write."
  @spec state_variables(map()) :: [String.t()]
  def state_variables(%{"nodes" => nodes}) when is_list(nodes) do
    nodes
    |> Enum.flat_map(fn node ->
      data = node["data"] || %{}

      case @written[node["type"]] do
        nil -> Enum.map(data["state_schema"] || [], & &1["name"])
        {key, default} -> [data[key] || default]
      end
    end)
    |> Enum.reject(&(&1 in [nil, ""]))
    |> Enum.uniq()
  end

  def state_variables(_definition), do: []

  @doc "What gives its value to each field of the answer, after a field has another name or is gone."
  @spec follow_fields([map()] | nil, [map()], [map()]) :: [map()]
  def follow_fields(mapping, before, fields) do
    names = Enum.map(fields, & &1["name"])

    renamed =
      if length(before) == length(fields),
        do: before |> Enum.map(& &1["name"]) |> Enum.zip(names) |> Map.new(),
        else: %{}

    for entry <- mapping || [],
        name = Map.get(renamed, entry["response_field"], entry["response_field"]),
        name in names,
        do: %{entry | "response_field" => name}
  end

  @doc "The editor of the flow, or one of its executions."
  @spec edit_path(Phoenix.LiveView.Socket.t(), Ecto.UUID.t() | nil) :: String.t()
  def edit_path(socket, execution_id \\ nil) do
    base = "#{socket.assigns.project_path}/flows/#{socket.assigns.flow.id}/edit"
    if execution_id, do: base <> "?execution=" <> URI.encode_www_form(execution_id), else: base
  end

  @doc "The history of the flow: one filter by status, and one page."
  @spec history_path(String.t(), String.t(), pos_integer()) :: String.t()
  def history_path(flow_path, filter \\ "all", page \\ 1)
  def history_path(flow_path, filter, 1), do: "#{flow_path}?history=#{filter}"
  def history_path(flow_path, filter, page), do: "#{flow_path}?history=#{filter}&page=#{page}"

  @doc "What a person reads for a step: its name, or its type when nobody named it."
  @spec step_name(map()) :: String.t()
  def step_name(%{"type" => type} = node),
    do: node["data"]["name"] || node_type_map()[type][:label] || type

  # The fields of a step, as the panel calls them
  @labels %{
    "accumulator" => "Variable for the Results",
    "auth_type" => "Authentication",
    "batch_size" => "At the Same Time",
    "code" => "the code",
    "body_code" => "the code for each item",
    "duration_ms" => "How Long",
    "event_type" => "Event",
    "expected_status" => "Status of a Success",
    "expires_in_hours" => "Expires After (hours)",
    "expression" => "the expression",
    "instructions" => "Instructions",
    "item_variable" => "Name of Each Item",
    "limit" => "At Most",
    "log_level" => "Level in the Log",
    "max_retries" => "Tries Again, at Most",
    "max_turns" => "Maximum Turns",
    "message" => "the message",
    "method" => "Method",
    "skip_condition" => "Skip When",
    "source_expression" => "the list",
    "state_key" => "Variable for the Result",
    "timeout_ms" => "Time Limit",
    "undo_code" => "the code that undoes it",
    "url" => "URL"
  }

  @doc "Why a flow cannot be saved, with the names of the steps instead of their ids."
  @spec not_saved_text(String.t(), map()) :: String.t()
  def not_saved_text(reason, definition),
    do: "The flow is not saved yet: #{explain(reason, definition)}."

  @doc "Why the domain refused a definition, such as one that an active flow cannot run."
  @spec refused_text(Ecto.Changeset.t(), map()) :: String.t()
  def refused_text(%Ecto.Changeset{errors: errors}, definition) do
    case errors[:definition] do
      {reason, [validation: :active]} ->
        "This flow is active, so what you save must work: #{explain(reason, definition)}. " <>
          "Correct it, or pause the flow first, in the menu More."

      {reason, _options} ->
        not_saved_text(reason, definition)

      nil ->
        "Could not save flow."
    end
  end

  @doc "Why a flow cannot be active."
  @spec cannot_activate_text(String.t(), map()) :: String.t()
  def cannot_activate_text(reason, definition),
    do: "Cannot activate: #{explain(reason, definition)}."

  # The checks name a step as `node n2: field` or `n2.field: reason`
  defp explain(reason, definition) do
    nodes =
      for %{"id" => id, "type" => _} = node <- List.wrap(definition["nodes"]), do: {id, node}

    names = Map.new(nodes, fn {id, node} -> {id, step_name(node)} end)

    reason
    |> String.replace(~r/\b(n\d+)\.(\w+)(?:\.(\w+))?: /, &field_of_step(&1, names))
    # The names of the parts of a definition say nothing to a person
    |> String.replace(~r/invalid \w+ — /, "")
    |> replace(~r/node (n\d+)/, fn text, id ->
      if names[id], do: "in the step #{names[id]}", else: text
    end)
    |> replace(~r/\b(n\d+)\b/, fn text, id -> names[id] || text end)
    |> replace(~r/(: )(\w+)/, fn text, before, field ->
      if label = @labels[field], do: "#{before}#{label}", else: text
    end)
  end

  defp replace(text, pattern, fun), do: Regex.replace(pattern, text, fun)

  defp field_of_step(text, names) do
    case Regex.run(~r/(n\d+)\.(\w+)(?:\.(\w+))?: /, text, capture: :all_but_first) do
      [id, "input_mapping", field] -> "in the step #{names[id] || id}: the value of #{field}: "
      [id, field | _rest] -> "in the step #{names[id] || id}: #{field}: "
    end
  end

  @doc "The steps before a step, and how many of them can arrive."
  @spec entries(map() | nil, String.t()) :: %{arrives: :one | :many, steps: [map()]}
  def entries(definition, node_id) do
    %{arrives: arrives, nodes: ids} = Blackboex.FlowExecutor.entries(definition || %{}, node_id)
    nodes = Map.new((definition || %{})["nodes"] || [], &{&1["id"], &1})

    steps =
      for id <- ids, node = nodes[id] do
        %{id: id, type: node["type"], name: step_name(node)}
      end

    %{arrives: arrives, steps: steps}
  end

  @doc "Puts the data of the selected node, which the canvas may not have yet, in a definition."
  @spec merge_node_data(map(), map() | nil) :: map()
  def merge_node_data(%{"nodes" => nodes} = definition, %{id: id, data: %{} = data})
      when is_list(nodes) do
    nodes =
      Enum.map(nodes, fn node ->
        if to_string(node["id"]) in ["#{id}", "n#{id}"],
          do: Map.update(node, "data", data, &Map.merge(&1 || %{}, data)),
          else: node
      end)

    Map.put(definition, "nodes", nodes)
  end

  def merge_node_data(definition, _node), do: definition
end

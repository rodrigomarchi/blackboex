defmodule Blackboex.Flows.SampleInput do
  @moduledoc """
  Generates example input JSON from a flow's start node payload_schema.

  Used where a person starts a flow by hand, with a valid example that respects field types and constraints (enum, min/max, min_length, etc.).
  """

  alias Blackboex.Flows.Flow

  @default_string "example"
  @default_integer 42
  @default_float 3.14

  @spec generate(Flow.t()) :: map()
  def generate(%Flow{definition: definition}) when is_map(definition) do
    definition
    |> find_start_node()
    |> extract_payload_schema()
    |> generate_example()
  end

  def generate(_), do: %{}

  # ── Private ──────────────────────────────────────────────────────────────

  defp find_start_node(%{"nodes" => nodes}) when is_list(nodes) do
    Enum.find(nodes, &(&1["type"] == "start"))
  end

  defp find_start_node(_), do: nil

  defp extract_payload_schema(%{"data" => %{"payload_schema" => [_ | _] = schema}}) do
    schema
  end

  defp extract_payload_schema(_), do: []

  defp generate_example([]), do: %{}

  defp generate_example(fields) when is_list(fields) do
    fields
    |> Enum.filter(&(match?(%{"name" => _}, &1) and not file?(&1)))
    |> Map.new(fn field -> {field["name"], sample_value(field)} end)
  end

  # Nobody can invent a file: the person chooses it
  defp file?(%{"type" => "file"}), do: true
  defp file?(%{"type" => "array", "constraints" => %{"item_type" => "file"}}), do: true
  defp file?(_field), do: false

  defp sample_value(%{"type" => type} = field) do
    constraints = field["constraints"] || %{}
    sample_for_type(type, constraints, field)
  end

  defp sample_value(_), do: nil

  # As the fields of a form, the name says what the text is
  defp sample_text(name) do
    cond do
      name =~ "email" -> "ana@example.com"
      name =~ ~r/(^|_)date$/ -> Date.to_iso8601(Date.utc_today())
      true -> @default_string
    end
  end

  # ── String ──

  defp sample_for_type("string", %{"enum" => [first | _others]}, _field), do: first

  defp sample_for_type("string", constraints, field) do
    text = sample_text(field["name"] || "")
    times = ceil((constraints["min_length"] || 0) / String.length(text))
    text = String.duplicate(text, max(times, 1))
    if max = constraints["max_length"], do: String.slice(text, 0, max), else: text
  end

  # ── Integer ──

  defp sample_for_type("integer", constraints, _field) do
    min = constraints["min"]
    max = constraints["max"]

    cond do
      min -> min
      max && @default_integer > max -> max
      true -> @default_integer
    end
  end

  # ── Float ──

  defp sample_for_type("float", constraints, _field) do
    min = constraints["min"]
    max = constraints["max"]

    cond do
      min -> min
      max && @default_float > max -> max
      true -> @default_float
    end
  end

  # ── Boolean ──

  defp sample_for_type("boolean", _constraints, _field), do: true

  # ── Array ──

  defp sample_for_type("array", constraints, _field) do
    item_type = constraints["item_type"]
    item_fields = constraints["item_fields"] || []
    min_items = constraints["min_items"] || 1
    count = max(min_items, 1)

    cond do
      item_type == "object" && is_list(item_fields) ->
        item = generate_example(item_fields)
        List.duplicate(item, count)

      is_binary(item_type) ->
        item = sample_for_type(item_type, %{}, %{})
        List.duplicate(item, count)

      true ->
        []
    end
  end

  # ── Object ──

  defp sample_for_type("object", _constraints, %{"fields" => fields})
       when is_list(fields) do
    generate_example(fields)
  end

  defp sample_for_type("object", _constraints, _field), do: %{}

  # ── Unknown ──

  defp sample_for_type(_unknown, _constraints, _field), do: nil
end

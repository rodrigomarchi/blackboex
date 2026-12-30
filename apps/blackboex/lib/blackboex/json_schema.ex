defmodule Blackboex.JsonSchema do
  @moduledoc "JSON Schema of the data that flows and APIs describe, for models and for OpenAPI."

  @doc """
  From the fields of a flow (`FlowExecutor.SchemaValidator`).

  Limits such as `max_length` go in the description, because many providers refuse them as
  rules. A field that is not required can be `null`.
  """
  @spec from_fields([map()] | nil) :: map()
  def from_fields(fields) do
    fields = fields || []

    %{
      "type" => "object",
      "properties" => Map.new(fields, &{&1["name"], field(&1)}),
      "required" => for(%{"required" => true, "name" => name} <- fields, do: name),
      "additionalProperties" => false
    }
  end

  @doc "From the params of an API: a map of names to types."
  @spec from_params(map() | nil) :: map()
  def from_params(nil), do: %{"type" => "object"}

  def from_params(params) do
    properties = Map.new(params, fn {name, type} -> {name, %{"type" => param_type(type)}} end)
    %{"type" => "object", "properties" => properties}
  end

  @doc "A file. The model copies it from its input: it is only known by its id."
  @spec file() :: map()
  def file do
    %{
      "type" => "object",
      "description" => "A file, with the same file_id, name, type and size as in the input",
      "properties" => %{
        "file_id" => %{"type" => "string"},
        "name" => %{"type" => "string"},
        "type" => %{"type" => "string"},
        "size" => %{"type" => "integer"}
      },
      "required" => ["file_id", "name", "type", "size"],
      "additionalProperties" => false
    }
  end

  # ── Private ──────────────────────────────────────────────────

  defp field(%{"type" => type} = field) do
    constraints = field["constraints"] || %{}

    type
    |> value(field["fields"], constraints)
    |> describe(constraints)
    |> optional(field["required"])
  end

  defp value("object", fields, _constraints), do: from_fields(fields)

  defp value("array", _fields, constraints) do
    items = value(constraints["item_type"] || "string", constraints["item_fields"], %{})
    %{"type" => "array", "items" => items}
  end

  defp value("file", _fields, _constraints), do: file()
  defp value("float", _fields, _constraints), do: %{"type" => "number"}

  defp value("string", _fields, %{"enum" => [_ | _] = values}),
    do: %{"type" => "string", "enum" => values}

  defp value(type, _fields, _constraints), do: %{"type" => type}

  @limits [
    {"min_length", "at least % characters"},
    {"max_length", "at most % characters"},
    {"pattern", "matches the regular expression %"},
    {"min", "at least %"},
    {"max", "at most %"},
    {"min_items", "at least % items"},
    {"max_items", "at most % items"}
  ]

  defp describe(schema, constraints) do
    limits =
      for {key, text} <- @limits,
          value = constraints[key],
          value != "",
          do: String.replace(text, "%", to_string(value))

    if limits == [], do: schema, else: Map.put(schema, "description", Enum.join(limits, ", "))
  end

  defp optional(schema, true), do: schema

  defp optional(%{"enum" => values} = schema, _required),
    do: %{schema | "type" => ["string", "null"], "enum" => values ++ [nil]}

  defp optional(%{"type" => type} = schema, _required), do: %{schema | "type" => [type, "null"]}

  defp param_type("float"), do: "number"
  defp param_type("map"), do: "object"
  defp param_type(type) when type in ~w(integer number boolean array object), do: type
  defp param_type(_type), do: "string"
end

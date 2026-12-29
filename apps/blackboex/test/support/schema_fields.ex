defmodule Blackboex.SchemaFields do
  @moduledoc "Fields of a payload schema, for the tests of flows. `opts` replaces any key."

  @spec string_field(String.t(), map()) :: map()
  def string_field(name, opts \\ %{}), do: schema_field(name, "string", opts)

  @spec integer_field(String.t(), map()) :: map()
  def integer_field(name, opts \\ %{}), do: schema_field(name, "integer", opts)

  @spec float_field(String.t(), map()) :: map()
  def float_field(name, opts \\ %{}), do: schema_field(name, "float", opts)

  @spec boolean_field(String.t(), map()) :: map()
  def boolean_field(name, opts \\ %{}), do: schema_field(name, "boolean", opts)

  @spec schema_field(String.t(), String.t(), map()) :: map()
  def schema_field(name, type, opts \\ %{}) do
    Map.merge(%{"name" => name, "type" => type, "required" => false, "constraints" => %{}}, opts)
  end
end

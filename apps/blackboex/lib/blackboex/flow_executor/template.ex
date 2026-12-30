defmodule Blackboex.FlowExecutor.Template do
  @moduledoc """
  Text with values of the flow: `{{input.customer.email}}`, `{{state.total}}` or all of it,
  `{{input}}`. A list takes a position: `{{input.items.0.name}}`.

  Objects and lists become JSON. A value that does not exist becomes an empty text.
  """

  alias Blackboex.FlowExecutor.Node

  @placeholder ~r/\{\{\s*(input|state)((?:\.[\w-]+)*)\s*\}\}/

  @only_placeholder ~r/\A\s*\{\{\s*(input|state)((?:\.[\w-]+)*)\s*\}\}\s*\z/

  @doc "Fills the text. `fun` receives each value before it goes in, for example to encode it."
  @spec render(String.t(), Node.arguments(), (String.t() -> String.t())) :: String.t()
  def render(template, %{input: input, state: state}, fun \\ &Function.identity/1) do
    scopes = %{"input" => input, "state" => state}

    Regex.replace(@placeholder, template, fn _all, scope, path ->
      scopes[scope] |> read(path) |> text() |> fun.()
    end)
  end

  @doc """
  The value of a text. One placeholder and nothing else keeps the value as it is, so a number is
  still a number.
  """
  @spec value(term(), Node.arguments()) :: term()
  def value(template, %{input: input, state: state} = arguments) when is_binary(template) do
    case Regex.run(@only_placeholder, template) do
      [_all, scope, path] -> read(%{"input" => input, "state" => state}[scope], path)
      nil -> render(template, arguments)
    end
  end

  def value(value, _arguments), do: value

  defp read(scope, path), do: path |> String.split(".", trim: true) |> Enum.reduce(scope, &get/2)

  defp get(key, %{} = map), do: Map.get(map, key)

  defp get(key, list) when is_list(list) do
    case Integer.parse(key) do
      {index, ""} -> Enum.at(list, index)
      _not_index -> nil
    end
  end

  defp get(_key, _value), do: nil

  defp text(nil), do: ""
  defp text(value) when is_map(value) or is_list(value), do: Jason.encode!(value)
  defp text(value), do: to_string(value)
end

defmodule Blackboex.FlowExecutor.Template do
  @moduledoc """
  Text with values of the flow: `{{input.customer.email}}`, `{{state.total}}` or all of it,
  `{{input}}`. A list takes a position: `{{input.items.0.name}}`.

  A file has `name`, `type`, `size` and also `link`, an address where anyone can download it for
  7 days: `{{input.invoice.link}}`.

  Objects and lists become JSON. A value that does not exist becomes an empty text.
  """

  alias Blackboex.Files
  alias Blackboex.FlowExecutor.Node

  @link_days 7

  @placeholder ~r/\{\{\s*(input|state)((?:\.[\w-]+)*)\s*\}\}/

  @only_placeholder ~r/\A\s*\{\{\s*(input|state)((?:\.[\w-]+)*)\s*\}\}\s*\z/

  @doc "Fills the text. `fun` receives each value before it goes in, for example to encode it."
  @spec render(String.t(), Node.arguments(), (String.t() -> String.t())) :: String.t()
  def render(template, arguments, fun \\ &Function.identity/1) do
    Regex.replace(@placeholder, template, fn _all, scope, path ->
      arguments |> read(scope, path) |> text() |> fun.()
    end)
  end

  @doc "The values of all the placeholders, as they are."
  @spec values(String.t(), Node.arguments()) :: [term()]
  def values(template, arguments) do
    for [_all, scope, path] <- Regex.scan(@placeholder, template),
        do: read(arguments, scope, path)
  end

  @doc """
  The value of a text. One placeholder and nothing else keeps the value as it is, so a number is
  still a number.
  """
  @spec value(term(), Node.arguments()) :: term()
  def value(template, arguments) when is_binary(template) do
    case Regex.run(@only_placeholder, template) do
      [_all, scope, path] -> read(arguments, scope, path)
      nil -> render(template, arguments)
    end
  end

  def value(value, _arguments), do: value

  defp read(arguments, scope, path) do
    keys = String.split(path, ".", trim: true)
    data = if scope == "input", do: arguments.input, else: arguments.state
    Enum.reduce(keys, data, &get(&1, &2, arguments[:project_id]))
  end

  defp get("link", %{"file_id" => id} = map, project_id)
       when project_id != nil and not is_map_key(map, "link") do
    with %{} = file <- Files.get(project_id, id) do
      {_file, address} = Files.open_link(file, @link_days)
      address
    end
  end

  defp get(key, data, _project_id), do: get(key, data)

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

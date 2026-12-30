defmodule BlackboexWeb.FlowLive.RunFiles do
  @moduledoc "The files that a person chose to run a flow by hand, inside its input."

  alias Blackboex.Files
  alias BlackboexWeb.FileUploads
  alias Phoenix.LiveView.Socket

  @doc "Saves the files and writes them where the Start step wants them. The error is for people."
  @spec add(Socket.t(), map()) :: {:ok, map()} | {:error, String.t()}
  def add(%{assigns: %{run_fields: fields}} = socket, input) do
    with {:ok, uploads} <- FileUploads.read_fields(socket, fields),
         {:ok, stored} <- FileUploads.store_fields(socket, uploads) do
      {:ok, Enum.reduce(fields, input, &put(&2, &1, stored[&1.name]))}
    else
      {:error, errors} ->
        {:error, Enum.map_join(errors, ". ", fn {name, problem} -> "#{name}: #{problem}" end)}
    end
  end

  defp put(input, _field, []), do: input

  defp put(input, %{name: name, type: type}, files) do
    references = Enum.map(files, &Files.reference/1)
    value = if type == "file", do: hd(references), else: references
    put_path(input, String.split(name, "."), value)
  end

  defp put_path(map, [key], value), do: Map.put(map, key, value)

  defp put_path(map, [key | rest], value) do
    group = if is_map(map[key]), do: map[key], else: %{}
    Map.put(map, key, put_path(group, rest, value))
  end
end

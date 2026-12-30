defmodule Blackboex.Flows.Changes do
  @moduledoc """
  What is different between two definitions of a flow, in the terms of the editor: steps and
  connections. A step that only moved on the canvas is not a change of what the flow does.
  """

  alias Blackboex.CodeGen.DiffEngine

  @type field :: %{name: String.t(), lines: [{:eq | :ins | :del, [String.t()]}]}
  @type step :: %{
          id: String.t(),
          type: String.t(),
          name: String.t() | nil,
          change: :added | :removed | :changed,
          fields: [field()]
        }
  @type connection :: %{
          change: :added | :removed,
          from: String.t(),
          port: non_neg_integer(),
          to: String.t()
        }
  @type t :: %{steps: [step()], connections: [connection()], moved: non_neg_integer()}

  @spec between(map(), map()) :: t()
  def between(before, later) do
    old = nodes(before)
    new = nodes(later)
    ids = Enum.uniq(ids(later) ++ ids(before))
    names = Map.new(ids, &{&1, name(new[&1] || old[&1]) || &1})

    %{
      steps: Enum.flat_map(ids, &step(&1, old[&1], new[&1])),
      connections: connections(before, later, names),
      moved: Enum.count(ids, &moved?(old[&1], new[&1]))
    }
  end

  # ── Steps ────────────────────────────────────────────────────

  defp nodes(definition), do: Map.new(definition["nodes"] || [], &{&1["id"], &1})
  defp ids(definition), do: Enum.map(definition["nodes"] || [], & &1["id"])
  defp name(node), do: node["data"]["name"]

  defp step(_id, nil, node), do: [describe(node, :added, fields(%{}, node["data"]))]
  defp step(_id, node, nil), do: [describe(node, :removed, [])]

  defp step(_id, old, new) do
    case fields(typed(old, new), typed(new, old)) do
      [] -> []
      fields -> [describe(new, :changed, fields)]
    end
  end

  # The type is a field only when it changes
  defp typed(%{"type" => type} = node, %{"type" => type}), do: node["data"] || %{}
  defp typed(node, _other), do: Map.put(node["data"] || %{}, "type", node["type"])

  defp describe(node, change, fields),
    do: %{id: node["id"], type: node["type"], name: name(node), change: change, fields: fields}

  @doc "What is different between two maps of values, as the fields of a step."
  @spec fields(map(), map() | nil) :: [field()]
  def fields(old, new) do
    keys = Enum.uniq(Map.keys(old) ++ Map.keys(new || %{}))

    for key <- Enum.sort(keys),
        before = text(old[key]),
        later = text(new[key]),
        before != later,
        do: %{name: key, lines: lines(before, later)}
  end

  # An empty text has no lines, and not one empty line
  defp lines("", later), do: [ins: String.split(later, "\n")]
  defp lines(before, ""), do: [del: String.split(before, "\n")]
  defp lines(before, later), do: DiffEngine.compute_diff(before, later)

  defp text(nil), do: ""
  defp text(value) when is_binary(value), do: value
  defp text(value), do: Jason.encode!(value, pretty: true)

  defp moved?(%{"position" => old}, %{"position" => new}), do: old != new
  defp moved?(_old, _new), do: false

  # ── Connections ──────────────────────────────────────────────

  defp connections(before, later, names) do
    old = edges(before)
    new = edges(later)

    for {change, edges} <- [removed: old -- new, added: new -- old],
        {source, port, target} <- edges do
      %{
        change: change,
        from: Map.get(names, source, source),
        port: port,
        to: Map.get(names, target, target)
      }
    end
  end

  defp edges(definition),
    do: Enum.map(definition["edges"] || [], &{&1["source"], &1["source_port"], &1["target"]})
end

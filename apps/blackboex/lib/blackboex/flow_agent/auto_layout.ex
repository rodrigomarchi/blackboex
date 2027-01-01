defmodule Blackboex.FlowAgent.AutoLayout do
  @moduledoc """
  Assigns `position` coordinates to flow nodes that don't already have them.

  Goes from the start node (or any root — node with no incoming edges), places
  nodes at `x = 50 + depth * 200`, after all the ones that lead to them, and spreads
  siblings vertically around a center line. Disconnected subgraphs are
  stacked vertically below the main component, each separated by a gap.

  Nodes that already have a position are left untouched, so the order that the person gave
  to them stays. But when a node is on top of another one, which is what happens when the model
  puts a new step between two that were there, all of them are placed again.
  """

  alias Blackboex.FlowExecutor.Graph

  @base_x 50
  @base_y 250
  @col_width 200
  @row_height 150
  @component_gap 200

  # The size of a step in the editor. One with many ways out is higher
  @node_width 180
  @node_height 85

  @spec apply(map()) :: map()
  def apply(%{"nodes" => []} = definition), do: definition

  def apply(%{"nodes" => nodes, "edges" => edges} = definition)
      when is_list(nodes) and is_list(edges) do
    # What is not a node or an edge is for the validation to say
    if Enum.all?(nodes ++ edges, &is_map/1),
      do: Map.put(definition, "nodes", place(nodes, edges)),
      else: definition
  end

  def apply(definition), do: definition

  defp place(nodes, edges) do
    computed = compute_positions(nodes, edges)
    placed = Enum.map(nodes, &merge_position(&1, computed))

    if overlap?(placed),
      do: Enum.map(nodes, &merge_computed_position(&1, computed)),
      else: placed
  end

  defp overlap?([%{"position" => %{"x" => x, "y" => y}} | rest]) do
    Enum.any?(rest, fn %{"position" => other} ->
      abs(other["x"] - x) < @node_width and abs(other["y"] - y) < @node_height
    end) or overlap?(rest)
  end

  defp overlap?(_nodes), do: false

  defp merge_position(node, computed) do
    if has_position?(node) do
      node
    else
      merge_computed_position(node, computed)
    end
  end

  defp merge_computed_position(node, computed) do
    case computed[node["id"]] do
      nil -> node
      pos -> Map.put(node, "position", pos)
    end
  end

  defp has_position?(%{"position" => %{"x" => x, "y" => y}})
       when is_number(x) and is_number(y),
       do: true

  defp has_position?(_), do: false

  defp compute_positions(nodes, edges) do
    children_of = build_children(edges)
    parents_of = build_parents(edges)
    ordered_roots = roots(nodes, parents_of)

    # Each root seeds a component; iterate so orphan components stack.
    {components, _visited} =
      Enum.reduce(ordered_roots ++ unreachable_seeds(nodes, parents_of), {[], MapSet.new()}, fn
        seed_id, {comps, visited} ->
          if MapSet.member?(visited, seed_id) do
            {comps, visited}
          else
            {layers, visited} = layers(seed_id, children_of, parents_of, visited)
            {comps ++ [layers], visited}
          end
      end)

    layout_components(components)
  end

  defp build_children(edges) do
    edges
    |> Enum.sort_by(&{&1["source"] || "", &1["source_port"] || 0})
    |> Enum.reduce(%{}, fn e, acc ->
      Map.update(acc, e["source"], [e["target"]], fn list -> list ++ [e["target"]] end)
    end)
  end

  defp build_parents(edges) do
    Enum.reduce(edges, %{}, fn e, acc ->
      Map.update(acc, e["target"], [e["source"]], fn list -> [e["source"] | list] end)
    end)
  end

  defp roots(nodes, parents_of) do
    candidates = Enum.filter(nodes, fn n -> Map.get(parents_of, n["id"], []) == [] end)
    {starts, others} = Enum.split_with(candidates, &(&1["type"] == "start"))
    Enum.map(starts ++ others, & &1["id"])
  end

  # For pathological cases (cycles, nodes with no roots in their component),
  # fall back to starting from every remaining node in document order.
  defp unreachable_seeds(nodes, parents_of) do
    for n <- nodes, Map.get(parents_of, n["id"], []) != [], do: n["id"]
  end

  defp layers(seed_id, children_of, parents_of, visited) do
    ids = Enum.reject(Graph.order([seed_id], children_of), &(&1 in visited))

    # In a cycle, a node before this one can have no depth yet
    depths =
      Enum.reduce(ids, %{}, fn id, depths ->
        before = for parent <- Map.get(parents_of, id, []), depth = depths[parent], do: depth
        Map.put(depths, id, if(before == [], do: 0, else: Enum.max(before) + 1))
      end)

    {Enum.group_by(ids, &depths[&1]), MapSet.union(visited, MapSet.new(ids))}
  end

  defp layout_components(components) do
    {_, positions} =
      Enum.reduce(components, {@base_y, %{}}, fn layers, {y_top, acc} ->
        max_per_layer =
          layers
          |> Map.values()
          |> Enum.map(&length/1)
          |> Enum.max(fn -> 1 end)

        component_height = max_per_layer * @row_height
        center_y = y_top + div(component_height, 2)

        component_positions =
          for {depth, ids} <- layers, {id, i} <- Enum.with_index(ids), into: %{} do
            n = length(ids)
            offset = round((i - (n - 1) / 2) * @row_height)
            {id, %{"x" => @base_x + depth * @col_width, "y" => center_y + offset}}
          end

        {y_top + component_height + @component_gap, Map.merge(acc, component_positions)}
      end)

    positions
  end
end

defmodule Blackboex.FlowExecutor.Graph do
  @moduledoc """
  How the nodes of a flow are connected: their order, when each one can run and what it receives.

  A node can have many entries. It runs once, when each node before it ended or was left out, and
  at least one of them arrived. What it receives depends on the drawing and not on the execution:

  - `:one`: a decision before it lets only one of its entries arrive, so the input is the result
    of that node, the same as with one entry
  - `:many`: more than one can arrive. The input is a map with the result of each node that did, by
    its id

  The state has what all of them wrote. When two wrote the same variable, the one that comes later
  in the order of the flow wins, so the result is always the same.
  """

  alias Blackboex.FlowExecutor.ParsedFlow
  alias Blackboex.FlowExecutor.ParsedNode

  # The nodes that choose one of their exits
  @decisions [:condition, :approval]

  @enforce_keys [:order, :entries, :many]
  defstruct [:order, :entries, :many]

  @type results :: %{String.t() => map() | :skipped}
  @type t :: %__MODULE__{
          order: [String.t()],
          entries: %{String.t() => [ParsedFlow.edge()]},
          many: MapSet.t(String.t())
        }

  @doc "Also for a flow that is not finished, whose nodes are not all connected."
  @spec new([ParsedNode.t()], [ParsedFlow.edge()]) :: t()
  def new(nodes, edges) do
    starts = for %{type: :start, id: id} <- nodes, do: id
    order = order(starts, Enum.group_by(edges, & &1.source, & &1.target))
    entries = Enum.group_by(edges, & &1.target)
    many = many(order, entries, for(node <- nodes, decides?(node), do: node.id))
    %__MODULE__{order: order, entries: entries, many: many}
  end

  @doc """
  Every id after its previous ones, from the roots. Branches come one after the other. `children`
  are the ids that come after each one.
  """
  @spec order([String.t()], %{String.t() => [String.t()]}) :: [String.t()]
  def order(roots, children) do
    {order, _seen} = visit(roots, children, {[], %{}})
    order
  end

  # An id goes to the front when all that comes after it is there, so the last branch goes first
  defp visit(ids, children, done) do
    ids
    |> Enum.reverse()
    |> Enum.reduce(done, fn id, {order, seen} ->
      if is_map_key(seen, id) do
        {order, seen}
      else
        {order, seen} =
          visit(Map.get(children, id, []), children, {order, Map.put(seen, id, true)})

        {[id | order], seen}
      end
    end)
  end

  @doc "The ids of the nodes before a node."
  @spec previous(t(), String.t()) :: [String.t()]
  def previous(graph, id), do: graph |> entries(id) |> Enum.map(& &1.source) |> Enum.uniq()

  @doc "All the nodes that can lead to a node, in their order."
  @spec before(t(), String.t()) :: [String.t()]
  def before(graph, id) do
    children = Map.new(graph.order, &{&1, previous(graph, &1)})
    before = [id] |> order(children) |> MapSet.new() |> MapSet.delete(id)
    Enum.filter(graph.order, &(&1 in before))
  end

  @doc "How many of the entries of a node can arrive."
  @spec arrives(t(), String.t()) :: :one | :many
  def arrives(graph, id), do: if(id in graph.many, do: :many, else: :one)

  @doc "What to do with a node that has no result: `:skip` it when no branch arrives."
  @spec next(t(), results(), String.t()) :: :wait | :run | :skip
  def next(graph, results, id) do
    entries = entries(graph, id)

    cond do
      entries == [] -> :run
      not Enum.all?(entries, &is_map_key(results, &1.source)) -> :wait
      Enum.any?(entries, &arrived?(&1, results)) -> :run
      true -> :skip
    end
  end

  @doc "What a node receives. The start node receives the input of the flow."
  @spec received(t(), results(), String.t(), term()) :: %{input: term(), state: map()}
  def received(graph, results, id, input) do
    case {entries(graph, id), arrivals(graph, results, id)} do
      {[], _none} ->
        %{input: input, state: %{}}

      {_entries, []} ->
        %{input: nil, state: %{}}

      {_entries, ids} ->
        %{input: joined(graph, results, id, ids), state: state(graph, results, ids)}
    end
  end

  # ── Entries ──────────────────────────────────────────────────

  defp entries(graph, id), do: Map.get(graph.entries, id, [])

  # The test of a node can be of one that did not run that time, after a branch that was not taken
  defp arrivals(graph, results, id) do
    entries = Enum.filter(entries(graph, id), &match?(%{}, results[&1.source]))

    case Enum.filter(entries, &arrived?(&1, results)) do
      [] -> entries
      arrived -> arrived
    end
    |> Enum.map(& &1.source)
    |> Enum.uniq()
  end

  defp arrived?(edge, results) do
    case results[edge.source] do
      %{"branch" => branch} -> edge.source_port == branch
      %{} -> true
      _skipped -> false
    end
  end

  defp joined(graph, results, id, ids) do
    case arrives(graph, id) do
      :one -> results[hd(ids)]["output"]
      :many -> Map.new(ids, &{&1, results[&1]["output"]})
    end
  end

  # ── State ────────────────────────────────────────────────────

  defp state(_graph, results, [id]), do: results[id]["state"] || %{}

  # Each branch has a copy of the state, so an old value of one must not win over a new value of
  # another. Each variable goes with the place of the node that wrote it
  defp state(graph, results, ids) do
    written =
      graph.order
      |> Enum.with_index()
      |> Enum.reduce(%{}, fn {id, place}, written ->
        case results[id] do
          %{} = result ->
            received = merge(written, arrivals(graph, results, id))
            Map.put(written, id, mark(result["state"] || %{}, received, place))

          _none ->
            written
        end
      end)

    written |> merge(ids) |> Map.new(fn {name, {_place, value}} -> {name, value} end)
  end

  defp mark(state, received, place) do
    Map.new(state, fn {name, value} ->
      case received do
        %{^name => {_place, ^value} = same} -> {name, same}
        _written_here -> {name, {place, value}}
      end
    end)
  end

  defp merge(written, ids) do
    ids
    |> Enum.map(&Map.get(written, &1, %{}))
    |> Enum.reduce(%{}, fn state, all ->
      Map.merge(all, state, fn _name, one, other -> Enum.max_by([one, other], &elem(&1, 0)) end)
    end)
  end

  # ── Decisions ────────────────────────────────────────────────

  # A decision that can be skipped lets every branch run
  defp decides?(node),
    do: node.type in @decisions and node.data["skip_condition"] in [nil, ""]

  # For each node, the exits that the decisions before it must take for it to run
  defp many(order, entries, decisions) do
    {_needs, many} =
      Enum.reduce(order, {%{}, MapSet.new()}, fn id, {needs, many} ->
        ways = entries |> Map.get(id, []) |> Enum.map(&way(&1, needs, decisions))
        needs = Map.put(needs, id, any_way(ways))
        {needs, if(exclusive?(ways), do: many, else: MapSet.put(many, id))}
      end)

    many
  end

  defp way(edge, needs, decisions) do
    before = Map.get(needs, edge.source, %{})

    if edge.source in decisions,
      do: Map.put(before, edge.source, MapSet.new([edge.source_port])),
      else: before
  end

  defp any_way([]), do: %{}

  defp any_way(ways) do
    Enum.reduce(ways, fn way, all ->
      for {decision, exits} <- all, others = way[decision], into: %{} do
        {decision, MapSet.union(exits, others)}
      end
    end)
  end

  defp exclusive?([]), do: true

  defp exclusive?([way | others]) do
    Enum.all?(others, &never_both?(way, &1)) and exclusive?(others)
  end

  defp never_both?(way, other) do
    Enum.any?(way, fn {decision, exits} ->
      is_map_key(other, decision) and MapSet.disjoint?(exits, other[decision])
    end)
  end
end

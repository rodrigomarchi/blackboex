defmodule Blackboex.Flows.References do
  @moduledoc """
  What the steps of a flow use from its project: other flows, tables, collections and APIs.

  A definition names them by their id. In a package (`Blackboex.Flows.Package`), which has no
  project, by their slug.
  """

  @type kind :: String.t()
  @type t :: {kind(), String.t()}

  @steps %{
    "sub_flow" => {"flow", "flow_id"},
    "table" => {"table", "table_id"},
    "knowledge" => {"knowledge", "collection_id"},
    "approval" => {"flow", "link_flow_id"}
  }

  # The team can decide without a link
  @optional ["approval"]

  @spec list(map()) :: [t()]
  def list(definition) do
    definition |> nodes() |> Enum.flat_map(&of_node/1) |> Enum.uniq()
  end

  @doc """
  Changes each reference to what `fun` gives. With `nil`, a step has nothing chosen and the AI
  loses the tool.
  """
  @spec resolve(map(), (t() -> String.t() | nil)) :: map()
  def resolve(%{"nodes" => nodes} = definition, fun) when is_list(nodes),
    do: %{definition | "nodes" => Enum.map(nodes, &resolve_node(&1, fun))}

  def resolve(definition, _fun), do: definition

  @doc "The names of the steps that need something from the project and have nothing chosen."
  @spec empty_steps(map()) :: [String.t()]
  def empty_steps(definition) do
    for %{"type" => type, "id" => id, "data" => data} <- nodes(definition),
        type not in @optional,
        {_kind, field} <- List.wrap(@steps[type]),
        data[field] in [nil, ""],
        do: data["name"] || id
  end

  defp nodes(%{"nodes" => nodes}) when is_list(nodes), do: nodes
  defp nodes(_definition), do: []

  defp of_node(%{"type" => "ai", "data" => %{"tools" => tools}}) when is_list(tools),
    do: for(%{"type" => kind, "id" => id} <- tools, do: {kind, id})

  defp of_node(%{"type" => type, "data" => data}) do
    case @steps[type] do
      nil -> []
      {kind, field} -> for id <- [data[field]], id not in [nil, ""], do: {kind, id}
    end
  end

  # A file that a person changed can have anything here, and its validation comes later
  defp resolve_node(%{"type" => "ai", "data" => %{"tools" => tools} = data} = node, fun)
       when is_list(tools) do
    %{node | "data" => %{data | "tools" => Enum.flat_map(tools, &resolve_tool(&1, fun))}}
  end

  defp resolve_node(%{"type" => type, "data" => %{} = data} = node, fun) do
    with {kind, field} <- @steps[type],
         reference when is_binary(reference) and reference != "" <- data[field] do
      %{node | "data" => %{data | field => fun.({kind, reference}) || ""}}
    else
      _nothing -> node
    end
  end

  defp resolve_node(node, _fun), do: node

  defp resolve_tool(%{"type" => kind, "id" => id} = tool, fun) do
    case fun.({kind, id}) do
      nil -> []
      id -> [%{tool | "id" => id}]
    end
  end

  defp resolve_tool(tool, _fun), do: [tool]
end

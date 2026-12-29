defmodule Blackboex.Samples.FlowTemplates.Builder do
  @moduledoc """
  Short forms of the maps that repeat in every sample flow: nodes, edges, schema fields and
  response mappings. The results have the format of `flow.definition`.
  """

  @type endpoints ::
          {String.t(), String.t()} | {String.t(), non_neg_integer(), String.t()}

  @doc "A flow definition, in the version that the executor reads."
  @spec definition([map()], [map()]) :: map()
  def definition(nodes, edges), do: %{"version" => "1.0", "nodes" => nodes, "edges" => edges}

  @doc "A node at `{x, y}`."
  @spec node(String.t(), String.t(), {number(), number()}, map()) :: map()
  def node(id, type, {x, y}, data),
    do: %{"id" => id, "type" => type, "position" => %{"x" => x, "y" => y}, "data" => data}

  @doc """
  Numbered edges (`e1`, `e2`…). `{"n1", "n2"}` leaves from the first output of `n1`, and
  `{"n1", 1, "n2"}` from its second one.
  """
  @spec edges([endpoints()]) :: [map()]
  def edges(list) do
    for {endpoints, index} <- Enum.with_index(list, 1) do
      {source, port, target} = with {source, target} <- endpoints, do: {source, 0, target}

      %{
        "id" => "e#{index}",
        "source" => source,
        "source_port" => port,
        "target" => target,
        "target_port" => 0
      }
    end
  end

  @doc "Edges that connect `n1` to `n2`, `n2` to `n3`, up to the last node."
  @spec linear_edges(pos_integer()) :: [map()]
  def linear_edges(node_count),
    do: edges(for index <- 1..(node_count - 1)//1, do: {"n#{index}", "n#{index + 1}"})

  @doc "A field of a payload or response schema."
  @spec field(String.t(), String.t(), boolean(), map()) :: map()
  def field(name, type, required, constraints \\ %{}),
    do: %{"name" => name, "type" => type, "required" => required, "constraints" => constraints}

  @doc "An optional variable of the state schema, with its initial value."
  @spec variable(String.t(), String.t(), term()) :: map()
  def variable(name, type, initial_value),
    do: name |> field(type, false) |> Map.put("initial_value", initial_value)

  @doc "Copies a state variable to a field of the response. Both have the same name by default."
  @spec mapping(String.t(), String.t()) :: map()
  @spec mapping(String.t()) :: map()
  def mapping(response_field), do: mapping(response_field, response_field)

  def mapping(response_field, state_variable) do
    %{
      "response_field" => response_field,
      "state_variable" => state_variable
    }
  end
end

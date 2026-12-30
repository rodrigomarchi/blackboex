defmodule Blackboex.FlowExecutor.Nodes.Knowledge do
  @moduledoc """
  Searches the documents of a collection of the project.

  The question is a text with `{{input.x}}` and `{{state.x}}`. The output is the list of pieces
  that answer it, the best one first, as `Blackboex.Knowledge.hit_map/1` gives them. It is also in
  the state.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template
  alias Blackboex.Knowledge

  @max_pieces 20

  @doc "How many pieces a search can give."
  @spec max_pieces() :: pos_integer()
  def max_pieces, do: @max_pieces

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:error, String.t()}
  def run(arguments, context, options) do
    question = options[:query] |> Template.render(arguments) |> String.trim()

    case {Knowledge.get(context.project_id, options[:collection_id]), question} do
      {nil, _question} ->
        {:error, "the documents of this node do not exist in the project"}

      {_collection, ""} ->
        {:error, "there is nothing to search: the question is empty"}

      {collection, question} ->
        pieces =
          collection
          |> Knowledge.search(question, min(options[:limit], @max_pieces), context)
          |> Enum.map(&Knowledge.hit_map/1)

        {:ok, %{output: pieces, state: Map.put(arguments.state, options[:state_key], pieces)}}
    end
  end
end

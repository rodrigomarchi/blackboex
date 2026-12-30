defmodule Blackboex.FlowExecutions.NodeSteps do
  @moduledoc "The saved steps of the AI nodes."

  alias Blackboex.FlowExecutions.FlowExecutionQueries
  alias Blackboex.FlowExecutions.NodeStep
  alias Blackboex.Repo

  @spec list(Ecto.UUID.t()) :: [NodeStep.t()]
  def list(node_execution_id),
    do: node_execution_id |> FlowExecutionQueries.steps() |> Repo.all()

  @doc "Saves new steps together, after the ones the node has."
  @spec add(Ecto.UUID.t(), [map()]) :: [NodeStep.t()]
  def add(node_execution_id, steps) do
    {:ok, saved} =
      Repo.transact(fn ->
        first = Repo.aggregate(FlowExecutionQueries.steps(node_execution_id), :count)

        {:ok,
         for {attrs, position} <- Enum.with_index(steps, first) do
           %NodeStep{node_execution_id: node_execution_id}
           |> NodeStep.changeset(Map.put(attrs, :position, position))
           |> Repo.insert!()
         end}
      end)

    saved
  end

  @spec update(NodeStep.t(), map()) :: NodeStep.t()
  def update(step, attrs), do: step |> NodeStep.changeset(attrs) |> Repo.update!()
end

defmodule Blackboex.ApprovalsFixtures do
  @moduledoc "Test helpers for flows that wait for a person."

  alias Blackboex.Approvals.Approval
  alias Blackboex.FlowExecutor
  alias Blackboex.FlowsFixtures
  alias Blackboex.Repo

  @doc """
  Runs a flow that stops at an approval node, and returns the pending approval.

  Takes the options of `flow_fixture/1`, `:input`, and the data of the node: `:title`,
  `:message`, `:expires_in_hours` and `:link_flow_id`.
  """
  @spec approval_fixture(map()) :: Approval.t()
  def approval_fixture(attrs \\ %{}) do
    {node, attrs} = Map.split(attrs, [:title, :message, :expires_in_hours, :link_flow_id])
    {input, attrs} = Map.pop(attrs, :input, %{})
    data = Map.new(node, fn {key, value} -> {Atom.to_string(key), value} end)

    {:ok, %{halted: true, execution_id: id}} =
      attrs
      |> FlowsFixtures.flow_fixture()
      |> FlowsFixtures.set_definition!(FlowsFixtures.linear_definition([{"approval", data}]))
      |> FlowExecutor.execute_sync(input)

    Approval
    |> Repo.get_by!(flow_execution_id: id)
    |> Repo.preload([:decided_by, :node_step, flow_execution: :flow])
  end
end

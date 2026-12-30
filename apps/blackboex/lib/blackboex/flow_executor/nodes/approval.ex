defmodule Blackboex.FlowExecutor.Nodes.Approval do
  @moduledoc """
  Stops the flow until a person decides.

  Its input goes on unchanged, by the first output when it was approved and by the second when
  it was rejected or nobody decided in time. The decision is in `state["approval"]`.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) :: {:ok, map()} | {:wait, map()}
  def run(arguments, context, options) do
    context
    |> Approvals.request(%{
      title: Template.render(options[:title], arguments),
      message: Template.render(options[:message], arguments),
      payload: arguments.input,
      expires_at: expires_at(options[:expires_in_hours])
    })
    |> result(arguments)
  end

  defp expires_at(nil), do: nil
  defp expires_at(hours), do: DateTime.add(DateTime.utc_now(), hours, :hour)

  defp result(%{status: "pending"} = approval, _arguments),
    do: {:wait, %{waits_on: [approval.id]}}

  defp result(approval, %{input: input, state: state}) do
    # The same shape that the next nodes read after the state is saved
    decision = %{
      "status" => approval.status,
      "note" => approval.note,
      "decided_by" => approval.decided_by && approval.decided_by.email,
      "decided_at" => DateTime.to_iso8601(approval.decided_at)
    }

    branch = if approval.status == "approved", do: 0, else: 1
    {:ok, %{output: input, state: Map.put(state, "approval", decision), branch: branch}}
  end
end

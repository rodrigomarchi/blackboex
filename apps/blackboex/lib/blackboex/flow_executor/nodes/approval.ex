defmodule Blackboex.FlowExecutor.Nodes.Approval do
  @moduledoc """
  Stops the flow until a person decides.

  Its input goes on unchanged, by the first output when it was approved and by the second when
  it was rejected or nobody decided in time. The decision is in `state["approval"]`.

  With `:link_flow_id`, a person without an account can decide, in a page. The node runs that flow
  with the address of the page, and that flow sends it. It is a sub-flow of this one, so the address
  goes once, and this node fails when nobody could get it. The team can still decide.
  """

  @behaviour Blackboex.FlowExecutor.Node

  alias Blackboex.Approvals
  alias Blackboex.FlowExecutor.ChildFlow
  alias Blackboex.FlowExecutor.Node
  alias Blackboex.FlowExecutor.Template
  alias Blackboex.Flows

  @send_timeout_ms 60_000

  @impl true
  @spec run(Node.arguments(), Node.context(), keyword()) ::
          {:ok, map()} | {:error, String.t()} | {:wait, map()}
  def run(arguments, context, options) do
    approval =
      Approvals.request(context, %{
        title: Template.render(options[:title], arguments),
        message: Template.render(options[:message], arguments),
        payload: arguments.input,
        expires_at: expires_at(options[:expires_in_hours]),
        page?: options[:link_flow_id] != nil
      })

    if approval.status == "pending",
      do: wait(approval, context, options[:link_flow_id]),
      else: result(approval, arguments)
  end

  defp expires_at(nil), do: nil
  defp expires_at(hours), do: DateTime.add(DateTime.utc_now(), hours, :hour)

  defp wait(approval, _context, nil), do: {:wait, %{waits_on: [approval.id]}}

  defp wait(approval, context, flow_id) do
    case send_link(approval, context, Flows.get_project_flow(context.project_id, flow_id)) do
      {:ok, _output} -> {:wait, %{waits_on: [approval.id]}}
      # The team can decide before that flow ends
      {:wait, %{waits_on: ids}} -> {:wait, %{waits_on: [approval.id | ids]}}
      {:error, message} -> {:error, "the link of the approval was not sent: #{message}"}
    end
  end

  defp send_link(_approval, _context, nil), do: {:error, "its flow was not found"}

  defp send_link(approval, context, flow) do
    payload = %{
      "title" => approval.title,
      "message" => approval.message,
      "link" => Approvals.page_url(approval),
      "expires_at" => DateTime.to_iso8601(approval.expires_at),
      "input" => approval.payload
    }

    ChildFlow.run(flow, payload, context, context.node_id, @send_timeout_ms)
  end

  defp result(approval, %{input: input, state: state}) do
    # The same shape that the next nodes read after the state is saved
    decision = %{
      "status" => approval.status,
      "note" => approval.note,
      "decided_by" => Approvals.decided_by(approval),
      "decided_at" => DateTime.to_iso8601(approval.decided_at)
    }

    branch = if approval.status == "approved", do: 0, else: 1
    {:ok, %{output: input, state: Map.put(state, "approval", decision), branch: branch}}
  end
end

defmodule Blackboex.Approvals do
  @moduledoc """
  The Approvals context: decisions of people that flows wait for.

  A node calls `request/2` each time it runs. The first time it creates the approval; later it
  finds the same one, with the decision. A decision and the order to continue the flow are
  saved together, so neither is lost.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Approvals.Approval
  alias Blackboex.Approvals.ApprovalQueries
  alias Blackboex.FlowExecutions
  alias Blackboex.Repo
  alias Blackboex.Workers.FlowExecutionWorker

  @history 50

  @spec list_pending(Ecto.UUID.t()) :: [Approval.t()]
  def list_pending(project_id) do
    project_id
    |> ApprovalQueries.for_project()
    |> ApprovalQueries.pending()
    |> ApprovalQueries.oldest_first()
    |> Repo.all()
  end

  @spec count_pending(Ecto.UUID.t()) :: non_neg_integer()
  def count_pending(project_id) do
    project_id
    |> ApprovalQueries.for_project()
    |> ApprovalQueries.pending()
    |> Ecto.Query.exclude(:preload)
    |> Repo.aggregate(:count)
  end

  @doc "The last ones that were decided or that expired."
  @spec list_closed(Ecto.UUID.t()) :: [Approval.t()]
  def list_closed(project_id),
    do:
      project_id
      |> ApprovalQueries.for_project()
      |> ApprovalQueries.closed(@history)
      |> Repo.all()

  @spec get(Ecto.UUID.t(), String.t()) :: Approval.t() | nil
  def get(project_id, id) do
    with {:ok, id} <- Ecto.UUID.cast(id) do
      project_id |> ApprovalQueries.for_project() |> ApprovalQueries.by_id(id) |> Repo.one()
    else
      :error -> nil
    end
  end

  @doc """
  The approval of a node, or of one of its steps. `context` is the one of the node. Creates it
  the first time.
  """
  @spec request(map(), map()) :: Approval.t()
  def request(context, attrs) do
    node_id = context.node_execution_id
    query = ApprovalQueries.for_node(node_id, attrs[:node_step_id])
    Repo.one(query) || create(context, attrs)
  end

  @doc "Saves the decision of a person and continues the flow."
  @spec decide(Approval.t(), User.t(), :approved | :rejected, map()) ::
          {:ok, Approval.t()} | {:error, :already_decided | Ecto.Changeset.t()}
  def decide(%Approval{} = approval, %User{} = user, decision, attrs \\ %{})
      when decision in [:approved, :rejected] do
    changeset = Approval.decision_changeset(approval, attrs)

    with {:ok, %{note: note}} <- Ecto.Changeset.apply_action(changeset, :update),
         do: close(approval, status: "#{decision}", decided_by_id: user.id, note: note)
  end

  @doc "Closes the approvals whose time ended. Their flows continue without the approval."
  @spec expire_due() :: :ok
  def expire_due do
    for approval <- Repo.all(ApprovalQueries.expired(DateTime.utc_now())),
        do: close(approval, status: "expired")

    :ok
  end

  @doc "Closes what an execution still asks, because it ended. Call `broadcast/1` after the commit."
  @spec cancel(Ecto.UUID.t()) :: :ok
  def cancel(execution_id) do
    execution_id
    |> ApprovalQueries.for_execution()
    |> ApprovalQueries.pending()
    |> Repo.update_all(set: [status: "cancelled", updated_at: DateTime.utc_now()])

    :ok
  end

  @doc "Sends `:approvals_changed` to the caller when the approvals of the project change."
  @spec subscribe(Ecto.UUID.t()) :: :ok | {:error, term()}
  def subscribe(project_id), do: Phoenix.PubSub.subscribe(Blackboex.PubSub, topic(project_id))

  @spec broadcast(Ecto.UUID.t()) :: :ok | {:error, term()}
  def broadcast(project_id),
    do: Phoenix.PubSub.broadcast(Blackboex.PubSub, topic(project_id), :approvals_changed)

  # ── Private ──────────────────────────────────────────────────

  defp topic(project_id), do: "approvals:#{project_id}"

  defp create(context, attrs) do
    approval =
      %Approval{
        organization_id: context.organization_id,
        project_id: context.project_id,
        flow_execution_id: context.execution_id,
        node_execution_id: context.node_execution_id,
        node_step_id: attrs[:node_step_id]
      }
      |> Approval.changeset(attrs)
      |> Repo.insert!()

    broadcast(approval.project_id)
    %{approval | decided_by: nil}
  end

  defp close(approval, changes) do
    now = DateTime.utc_now()
    changes = Keyword.merge(changes, decided_at: now, updated_at: now)
    pending = ApprovalQueries.pending() |> ApprovalQueries.by_id(approval.id)

    # The execution is locked first, always, so this and the end of the flow never block each other
    result =
      FlowExecutions.answer_wait(approval.flow_execution_id, fn ->
        with {1, _none} <- Repo.update_all(pending, set: changes),
             {:ok, _job} <- FlowExecutionWorker.enqueue(approval.flow_execution_id) do
          {:ok, get(approval.project_id, approval.id)}
        else
          {0, _none} -> {:error, :already_decided}
          {:error, changeset} -> {:error, changeset}
        end
      end)

    broadcast(approval.project_id)
    result
  end
end

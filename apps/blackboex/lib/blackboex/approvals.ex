defmodule Blackboex.Approvals do
  @moduledoc """
  The Approvals context: decisions of people that flows wait for.

  A node calls `request/2` each time it runs. The first time it creates the approval; later it
  finds the same one, with the decision. A decision and the order to continue the flow are
  saved together, so neither is lost.

  An approval can have a page of its own, for a person without an account. Its address has a
  `token` that cannot be guessed, and stops working with the decision or when the time ends.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Approvals.Approval
  alias Blackboex.Approvals.ApprovalQueries
  alias Blackboex.Audit
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows.Flow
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

  @doc "The approval of a page."
  @spec get_by_token(String.t()) :: Approval.t() | nil
  def get_by_token(token), do: token |> ApprovalQueries.by_token() |> Repo.one()

  @doc "The address of its page, or `nil` when only the team decides."
  @spec page_url(Approval.t()) :: String.t() | nil
  def page_url(%Approval{token: nil}), do: nil
  def page_url(%Approval{token: token}), do: Blackboex.public_url("/a/#{token}")

  @doc "What the flow that sends the link of a page receives."
  @spec link_input(Approval.t()) :: map()
  def link_input(approval) do
    %{
      "title" => approval.title,
      "message" => approval.message,
      "link" => page_url(approval),
      "expires_at" => DateTime.to_iso8601(approval.expires_at),
      "input" => approval.payload
    }
  end

  @doc "If a flow can send the link: its Start step cannot require what `link_input/1` does not have."
  @spec can_send_link?(Flow.t()) :: boolean()
  def can_send_link?(flow) do
    text = "text"
    sample = %Approval{title: text, message: text, token: text, expires_at: DateTime.utc_now()}
    FlowExecutor.accepts?(flow, link_input(sample), ["input"])
  end

  @doc "Its status now: the time can end some seconds before the status says so."
  @spec status(Approval.t()) :: String.t()
  def status(%Approval{status: "pending", expires_at: %DateTime{} = expires_at}) do
    if DateTime.after?(expires_at, DateTime.utc_now()), do: "pending", else: "expired"
  end

  def status(%Approval{status: status}), do: status

  @doc "Who decided: the email of a person of the team, or the name that a visitor wrote."
  @spec decided_by(Approval.t()) :: String.t() | nil
  def decided_by(%Approval{decided_by: %User{email: email}}), do: email
  def decided_by(%Approval{decided_by_name: name}), do: name

  @doc """
  The approval of a node, or of one of its steps. `context` is the one of the node. Creates it
  the first time. With `page?: true`, it has a page for a person without an account.
  """
  @spec request(map(), map()) :: Approval.t()
  def request(context, attrs) do
    node_id = context.node_execution_id
    query = ApprovalQueries.for_node(node_id, attrs[:node_step_id])
    Repo.one(query) || create(context, attrs)
  end

  @doc """
  Saves the decision and continues the flow. It comes from a person of the team, or from a
  `:visitor` of the page, who writes their name in `decided_by_name`.
  """
  @spec decide(Approval.t(), User.t() | :visitor, :approved | :rejected, map()) ::
          {:ok, Approval.t()} | {:error, :already_decided | Ecto.Changeset.t()}
  def decide(approval, by, decision, attrs \\ %{})

  def decide(%Approval{} = approval, %User{} = user, decision, attrs)
      when decision in [:approved, :rejected] do
    changeset = Approval.decision_changeset(approval, attrs)

    with {:ok, %{note: note}} <- Ecto.Changeset.apply_action(changeset, :update),
         do:
           approval
           |> close(open(), status: "#{decision}", decided_by_id: user.id, note: note)
           |> Audit.record("approval.#{decision}", by: user)
  end

  def decide(%Approval{token: token} = approval, :visitor, decision, attrs)
      when is_binary(token) and decision in [:approved, :rejected] do
    changeset = Approval.visitor_changeset(approval, attrs)

    with {:ok, %{note: note, decided_by_name: name}} <-
           Ecto.Changeset.apply_action(changeset, :update),
         do:
           approval
           |> close(open(), status: "#{decision}", decided_by_name: name, note: note)
           |> Audit.record("approval.#{decision}", detail: "#{name}, with the link")
  end

  @doc "What a visitor writes in the page, for its form."
  @spec change_visitor(Approval.t(), map()) :: Ecto.Changeset.t()
  defdelegate change_visitor(approval, attrs), to: Approval, as: :visitor_changeset

  @doc "Closes the approvals whose time ended. Their flows continue without the approval."
  @spec expire_due() :: :ok
  def expire_due do
    for approval <- Repo.all(ApprovalQueries.expired(DateTime.utc_now())),
        do: close(approval, ApprovalQueries.pending(), status: "expired")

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
        node_step_id: attrs[:node_step_id],
        token: if(attrs[:page?], do: Approval.new_token())
      }
      |> Approval.changeset(attrs)
      |> Repo.insert!()

    broadcast(approval.project_id)
    %{approval | decided_by: nil}
  end

  defp open, do: ApprovalQueries.open(DateTime.utc_now())

  # Only if it is still in `query`, so there is one decision
  defp close(approval, query, changes) do
    now = DateTime.utc_now()
    changes = Keyword.merge(changes, decided_at: now, updated_at: now)
    query = ApprovalQueries.by_id(query, approval.id)

    # The execution is locked first, always, so this and the end of the flow never block each other
    result =
      FlowExecutions.answer_wait(approval.flow_execution_id, fn ->
        with {1, _none} <- Repo.update_all(query, set: changes),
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

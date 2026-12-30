defmodule Blackboex.Interfaces do
  @moduledoc """
  The Interfaces context: the pages where people start a flow, without knowing that it exists.

  A form has the fields of the Start step of its flow, and each answer is an execution of it.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Interfaces.FormField
  alias Blackboex.Interfaces.FormFields
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Interfaces.InterfaceQueries
  alias Blackboex.Interfaces.Starters
  alias Blackboex.Organizations
  alias Blackboex.Projects
  alias Blackboex.Repo

  @type result :: :running | :waiting | :failed | {:done, term()}

  # ── Pages ────────────────────────────────────────────────────

  @spec list(Ecto.UUID.t(), String.t()) :: [Interface.t()]
  def list(project_id, kind),
    do: project_id |> InterfaceQueries.for_project(kind) |> Repo.all()

  @doc "One of the project, with its flow."
  @spec get(Ecto.UUID.t(), String.t(), String.t()) :: Interface.t() | nil
  def get(project_id, kind, id) do
    with {:ok, id} <- Ecto.UUID.cast(id) do
      project_id
      |> InterfaceQueries.for_project(kind)
      |> InterfaceQueries.by_id(id)
      |> Repo.one()
    else
      :error -> nil
    end
  end

  @spec for_flow(Ecto.UUID.t(), String.t()) :: Interface.t() | nil
  def for_flow(flow_id, kind), do: flow_id |> InterfaceQueries.for_flow(kind) |> Repo.one()

  @spec change(Interface.t(), map()) :: Ecto.Changeset.t()
  defdelegate change(interface, attrs \\ %{}), to: Interface, as: :changeset

  @doc "The page of a flow. When it already has one of this kind, that one."
  @spec create(Flow.t(), String.t(), map()) ::
          {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def create(%Flow{} = flow, kind, attrs \\ %{}) do
    case for_flow(flow.id, kind) do
      nil ->
        %Interface{flow_id: flow.id, flow: flow, kind: kind}
        |> change(Map.merge(%{title: flow.name, description: flow.description}, attrs))
        |> Repo.insert()

      interface ->
        {:ok, interface}
    end
  end

  @spec update(Interface.t(), map()) :: {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def update(interface, attrs), do: interface |> change(attrs) |> Repo.update()

  @spec delete(Interface.t()) :: {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def delete(interface), do: Repo.delete(interface)

  @doc "Opens the page. It needs an active flow, so a draft one is activated too."
  @spec publish(Interface.t()) :: {:ok, Interface.t()} | {:error, term()}
  def publish(%{flow: flow} = interface) do
    Repo.transact(fn ->
      with {:ok, flow} <- activate(flow),
           {:ok, interface} <- set_published(interface, true),
           do: {:ok, %{interface | flow: flow}}
    end)
  end

  @spec unpublish(Interface.t()) :: {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def unpublish(interface), do: set_published(interface, false)

  # ── Starting points ──────────────────────────────────────────

  defdelegate starters(), to: Starters, as: :all

  @doc "Creates a table, a flow that writes in it, and the form of this flow."
  @spec create_from_starter(Projects.Project.t(), User.t(), String.t()) ::
          {:ok, Interface.t()} | {:error, term()}
  defdelegate create_from_starter(project, user, starter_id), to: Starters, as: :create

  # ── Fields of a form ─────────────────────────────────────────

  @doc "The fields that the form has now."
  @spec fields(Interface.t()) :: [FormField.t()]
  def fields(form), do: FormFields.resolve(Flows.payload_schema(form.flow), form.fields)

  @doc "The values of an answer, by the name of the field."
  @spec answer_values([FormField.t()], FlowExecution.t()) :: map()
  def answer_values(fields, execution), do: FormFields.values(fields, execution.input)

  # ── Who opens it ─────────────────────────────────────────────

  @doc "The page of a public address, with its flow, project and organization."
  @spec get_by_token(String.t(), String.t()) :: Interface.t() | nil
  def get_by_token(token, kind), do: token |> InterfaceQueries.by_token(kind) |> Repo.one()

  @doc "Whether it starts the flow now. A page that is not published yet or a flow that stopped do not."
  @spec open?(Interface.t()) :: boolean()
  def open?(%{published: published, flow: flow}), do: published and flow.status == "active"

  @doc "Needs the interface of `get_by_token/2`."
  @spec allowed?(Interface.t(), User.t() | nil) :: boolean()
  def allowed?(%{access: "public"}, _user), do: true
  def allowed?(_interface, nil), do: false

  def allowed?(%{flow: %{organization: org, project: project}}, user) do
    membership = Organizations.get_user_membership(org, user)
    Projects.user_has_project_access?(org, membership, project, user)
  end

  @doc """
  Starts the flow with the answers of a person. `values` has the text of each field, by name.
  In a page for the project, the input also says who answered: `submitted_by`.
  """
  @spec submit(Interface.t(), map(), User.t() | nil) ::
          {:ok, %{execution_id: Ecto.UUID.t()}}
          | {:error, :closed | :limit | {:fields, %{String.t() => String.t()}}}
  def submit(form, values, user) do
    schema = Flows.payload_schema(form.flow)

    with {:ok, input} <- FormFields.build_input(schema, fields(form), values) do
      start(form, input, user)
    else
      {:error, errors} -> {:error, {:fields, errors}}
    end
  end

  @doc "How the flow that this page started is now."
  @spec result(Interface.t(), Ecto.UUID.t()) :: result()
  def result(interface, execution_id) do
    interface.id
    |> InterfaceQueries.executions()
    |> InterfaceQueries.by_id(execution_id)
    |> Repo.one!()
    |> case do
      %{status: "completed", output: output} -> {:done, output}
      %{status: "failed"} -> :failed
      %{status: "halted"} -> :waiting
      _pending_or_running -> :running
    end
  end

  # ── Answers ──────────────────────────────────────────────────

  @doc "Newest first. Options: `:limit` and `:offset`."
  @spec list_answers(Interface.t(), keyword()) :: [FlowExecution.t()]
  def list_answers(interface, opts \\ []) do
    import Ecto.Query, only: [limit: 2, offset: 2]

    interface.id
    |> InterfaceQueries.executions()
    |> limit(^Keyword.get(opts, :limit, 50))
    |> offset(^Keyword.get(opts, :offset, 0))
    |> Repo.all()
  end

  @spec get_answer(Interface.t(), String.t()) :: FlowExecution.t() | nil
  def get_answer(interface, id) do
    with {:ok, id} <- Ecto.UUID.cast(id) do
      interface.id |> InterfaceQueries.executions() |> InterfaceQueries.by_id(id) |> Repo.one()
    else
      :error -> nil
    end
  end

  @doc "For each one, all its answers and the ones of each of the last `days`, oldest first."
  @spec answer_counts([Interface.t()], pos_integer()) :: %{
          Ecto.UUID.t() => %{total: non_neg_integer(), days: [non_neg_integer()]}
        }
  def answer_counts(interfaces, days) do
    ids = Enum.map(interfaces, & &1.id)
    today = Date.utc_today()
    first = Date.add(today, 1 - days)
    since = DateTime.new!(first, ~T[00:00:00])
    totals = ids |> InterfaceQueries.counts() |> Repo.all() |> Map.new()

    daily =
      for {id, day, count} <- Repo.all(InterfaceQueries.daily_counts(ids, since)),
          into: %{},
          do: {{id, day}, count}

    Map.new(ids, fn id ->
      by_day = for day <- Date.range(first, today), do: Map.get(daily, {id, day}, 0)
      {id, %{total: Map.get(totals, id, 0), days: by_day}}
    end)
  end

  # ── Private ──────────────────────────────────────────────────

  defp activate(%{status: "active"} = flow), do: {:ok, flow}
  defp activate(flow), do: Flows.activate_flow(flow)

  defp set_published(interface, published),
    do: interface |> Ecto.Changeset.change(published: published) |> Repo.update()

  # The lock makes the count exact when many people send at the same time
  defp start(interface, input, user) do
    Repo.transact(fn ->
      Repo.get!(Interface, interface.id, lock: "FOR UPDATE")
      current = get_by_token(interface.token, interface.kind)

      cond do
        not (open?(current) and allowed?(current, user)) -> {:error, :closed}
        limit_reached?(current) -> {:error, :limit}
        true -> run(current, input, user)
      end
    end)
  end

  defp limit_reached?(%{access: "project"}), do: false

  defp limit_reached?(interface) do
    hour_ago = DateTime.add(DateTime.utc_now(), -1, :hour)
    query = interface.id |> InterfaceQueries.executions() |> InterfaceQueries.since(hour_ago)
    Repo.aggregate(query, :count) >= interface.hourly_limit
  end

  defp run(interface, input, user) do
    input =
      if interface.access == "project",
        do: Map.put(input, "submitted_by", user.email),
        else: input

    FlowExecutor.execute_async(interface.flow, input, %{interface_id: interface.id})
  end
end

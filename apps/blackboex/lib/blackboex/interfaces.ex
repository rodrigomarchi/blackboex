defmodule Blackboex.Interfaces do
  @moduledoc """
  The Interfaces context: the pages where people start a flow, without knowing that it exists.

  A form has the fields of the Start step of its flow, and each answer is an execution of it. In a
  chat, each message is one, and gets the conversation before it.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Audit
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Interfaces.Conversations
  alias Blackboex.Interfaces.Entry
  alias Blackboex.Interfaces.FormField
  alias Blackboex.Interfaces.FormFields
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Interfaces.InterfaceQueries
  alias Blackboex.Interfaces.Result
  alias Blackboex.Interfaces.Starters
  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Collection
  alias Blackboex.LLM
  alias Blackboex.Projects
  alias Blackboex.Repo
  alias Blackboex.Tables
  alias Blackboex.Tables.DataTable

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
  def update(interface, attrs) do
    changeset = change(interface, attrs)
    result = Repo.update(changeset)

    if is_map_key(changeset.changes, :access) or is_map_key(changeset.changes, :sites),
      do: Audit.record(result, "#{interface.kind}.access_changed", detail: open_to(result)),
      else: result
  end

  defp open_to({:ok, %{access: "project"}}), do: "only the project"
  defp open_to({:ok, %{sites: []}}), do: "anyone with the address"
  defp open_to({:ok, %{sites: sites}}), do: "anyone, and inside #{Enum.join(sites, ", ")}"
  defp open_to({:error, _changeset}), do: nil

  @spec delete(Interface.t()) :: {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def delete(interface),
    do: interface |> Repo.delete() |> Audit.record("#{interface.kind}.deleted")

  @doc """
  Opens the page. It needs an active flow, so a draft one is activated too. A text says why the
  flow cannot run.
  """
  @spec publish(Interface.t()) :: {:ok, Interface.t()} | {:error, term()}
  def publish(%{flow: flow} = interface) do
    Repo.transact(fn ->
      with :ok <- fits(interface),
           {:ok, flow} <- activate(flow),
           {:ok, interface} <- set_published(interface, true),
           do: {:ok, %{interface | flow: flow}}
    end)
  end

  @spec unpublish(Interface.t()) :: {:ok, Interface.t()} | {:error, Ecto.Changeset.t()}
  def unpublish(interface), do: set_published(interface, false)

  @doc "Whether its flow has an AI step, and the project has no provider to run it."
  @spec missing_ai?(Interface.t()) :: boolean()
  def missing_ai?(%{flow: flow}) do
    Enum.any?(flow.definition["nodes"] || [], &(&1["type"] == "ai")) and
      not LLM.configured?(flow.project_id)
  end

  @doc "The tables that its flow uses, in a table step or as a tool of the AI, with their rows."
  @spec tables(Interface.t()) :: [{DataTable.t(), non_neg_integer()}]
  def tables(%{flow: flow}) do
    references = Flows.references(flow)
    counts = Tables.row_counts(flow.project_id)

    for table <- Tables.list(flow.project_id),
        {"table", table.id} in references,
        do: {table, Map.get(counts, table.id, 0)}
  end

  @doc "The collections of documents that its flow searches, with how many documents they have."
  @spec collections(Interface.t()) :: [{Collection.t(), non_neg_integer()}]
  def collections(%{flow: flow}) do
    references = Flows.references(flow)
    counts = Knowledge.counts(flow.project_id)

    for collection <- Knowledge.list(flow.project_id),
        {"knowledge", collection.id} in references,
        do: {collection, (counts[collection.id] || %{}) |> Map.values() |> Enum.sum()}
  end

  @doc "Whether another site, such as `https://shop.example`, can show the page inside it."
  @spec shows_in?(Interface.t(), String.t()) :: boolean()
  defdelegate shows_in?(interface, origin), to: Interface

  # ── Starting points ──────────────────────────────────────────

  @spec starters(String.t()) :: [map()]
  defdelegate starters(kind), to: Starters, as: :all

  @doc "Creates the table or the documents that it needs, a flow that uses them, and its page."
  @spec create_from_starter(Projects.Project.t(), User.t() | nil, String.t(), String.t(), map()) ::
          {:ok, Interface.t()} | {:error, term()}
  def create_from_starter(project, user, kind, starter_id, flow_attrs \\ %{}),
    do: Starters.create(project, user, kind, starter_id, flow_attrs)

  # ── Fields of a form ─────────────────────────────────────────

  @doc "The fields that the form has now."
  @spec fields(Interface.t()) :: [FormField.t()]
  def fields(form), do: FormFields.resolve(Flows.payload_schema(form.flow), form.fields)

  @doc "The fields of a flow without a form, to start it by hand, and what an input has in them."
  @spec input_fields(Flow.t(), map()) :: {[FormField.t()], map()}
  def input_fields(flow, input),
    do: flow |> Flows.payload_schema() |> FormFields.resolve([]) |> FormFields.for_input(input)

  @doc "The input of the flow, from what a person typed in these fields, or what is wrong by field."
  @spec build_input(Flow.t(), [FormField.t()], map()) ::
          {:ok, map()} | {:error, %{String.t() => String.t()}}
  def build_input(flow, fields, values),
    do: flow |> Flows.payload_schema() |> FormFields.build_input(fields, values)

  @doc "The values of an answer, by the name of the field."
  @spec answer_values([FormField.t()], FlowExecution.t()) :: map()
  def answer_values(fields, execution), do: FormFields.values(fields, execution.input)

  # ── Who opens it ─────────────────────────────────────────────

  @doc "The page of a public address, with its flow, project and organization. Of any kind without one."
  @spec get_by_token(String.t(), String.t() | [String.t()]) :: Interface.t() | nil
  def get_by_token(token, kinds \\ Interface.kinds()),
    do: token |> InterfaceQueries.by_token(List.wrap(kinds)) |> Repo.one()

  @spec open?(Interface.t()) :: boolean()
  defdelegate open?(interface), to: Entry

  @spec allowed?(Interface.t(), User.t() | nil) :: boolean()
  defdelegate allowed?(interface, user), to: Entry

  # ── Forms ────────────────────────────────────────────────────

  @doc """
  Starts the flow with the answers of a person. `values` has the text of each field, by name, and
  a list of `%Upload{}` for the fields of files, or `{:error, text}` when it could not be read.
  In a page for the project, the input also says who answered: `submitted_by`.
  """
  @spec submit(Interface.t(), map(), User.t() | nil) ::
          {:ok, %{execution_id: Ecto.UUID.t()}}
          | {:error, :closed | :limit | {:fields, %{String.t() => String.t()}}}
  def submit(form, values, user) do
    Entry.start(form, user, fn form ->
      files = new_files(form, values, user)

      with {:ok, input} <- form_input(form, Map.merge(values, files)),
           :ok <- save_files(files),
           do: {:ok, input, %{}}
    end)
  end

  defp form_input(form, values) do
    with {:error, errors} <-
           FormFields.build_input(Flows.payload_schema(form.flow), fields(form), values),
         do: {:error, {:fields, errors}}
  end

  # Nothing is saved until all the answers are right
  defp new_files(form, values, user) do
    for field <- fields(form), field.max_files > 0, into: %{} do
      with uploads when not is_tuple(uploads) <- values[field.name],
           {:ok, files} <- Entry.new_files(form, List.wrap(uploads), user) do
        {field.name, files}
      else
        {:error, problem} -> {field.name, {:error, problem}}
      end
    end
  end

  defp save_files(files) do
    Enum.reduce_while(files, :ok, fn {name, files}, :ok ->
      case Entry.save_files(files) do
        :ok -> {:cont, :ok}
        {:error, problem} -> {:halt, {:error, {:fields, %{name => problem}}}}
      end
    end)
  end

  @doc "How the flow that this page started is now, or `nil` when the page did not start it."
  @spec result(Interface.t(), String.t()) :: Result.t() | nil
  def result(interface, execution_id) do
    with {:ok, id} <- Ecto.UUID.cast(execution_id),
         executions = InterfaceQueries.executions(interface.id),
         %FlowExecution{} = execution <-
           executions |> InterfaceQueries.by_id(id) |> Repo.one() do
      Result.of(execution)
    else
      _not_here -> nil
    end
  end

  @doc "The text to read in what a flow gave, or `nil` when it is data."
  @spec result_text(term()) :: String.t() | nil
  defdelegate result_text(output), to: Result, as: :text

  # ── Chats ────────────────────────────────────────────────────

  @spec chat_problem(Flow.t()) :: String.t() | nil
  defdelegate chat_problem(flow), to: Conversations, as: :problem

  @spec max_message_length() :: pos_integer()
  defdelegate max_message_length, to: Conversations, as: :max_length

  @doc "Starts the flow with a message. Without a conversation, it creates one."
  @spec send_message(Interface.t(), String.t() | nil, Conversations.message(), User.t() | nil) ::
          {:ok, Ecto.UUID.t()} | {:error, Conversations.problem()}
  defdelegate send_message(chat, conversation_id, message, user), to: Conversations

  @doc "How many files a message can have."
  @spec max_message_files() :: pos_integer()
  defdelegate max_message_files, to: Conversations, as: :max_files

  @doc "The conversation for the person who has it: messages and answers, oldest first."
  @spec turns_of(Interface.t(), String.t() | nil, User.t() | nil) :: [Conversations.turn()]
  defdelegate turns_of(chat, conversation_id, user), to: Conversations

  @doc "The same, for the project."
  @spec turns(Interface.t(), String.t() | nil) :: [Conversations.turn()]
  defdelegate turns(chat, conversation_id), to: Conversations

  @doc """
  Who calls it gets `{:writing, turn_id, text}` while the AI writes the answer of a turn. Each one
  has all the text until now. After `{:answered, turn_id}`, the answer is in `turns_of/3`.
  """
  @spec follow_answer(Ecto.UUID.t()) :: :ok | {:error, term()}
  defdelegate follow_answer(turn_id), to: Conversations, as: :follow

  @doc "The text of `follow_answer/1`, for a person to read."
  @spec unfinished_answer(String.t()) :: String.t()
  defdelegate unfinished_answer(text), to: Knowledge, as: :without_unfinished_sources

  @spec list_conversations(Interface.t(), keyword()) :: [Conversations.summary()]
  defdelegate list_conversations(chat, opts \\ []), to: Conversations, as: :list

  @spec count_conversations(Interface.t()) :: non_neg_integer()
  defdelegate count_conversations(chat), to: Conversations, as: :count

  # ── Answers ──────────────────────────────────────────────────

  @doc "Newest first. Options: `:limit` and `:offset`."
  @spec list_answers(Interface.t(), keyword()) :: [FlowExecution.t()]
  def list_answers(interface, opts \\ []) do
    interface.id
    |> InterfaceQueries.executions()
    |> InterfaceQueries.page(Keyword.get(opts, :limit, 50), Keyword.get(opts, :offset, 0))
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

  # ── How much they are used ───────────────────────────────────

  @doc """
  For each one, all the times that it started its flow and the ones of each of the last `days`,
  oldest first.
  """
  @spec use_counts([Interface.t()], pos_integer()) :: %{
          Ecto.UUID.t() => %{total: non_neg_integer(), days: [non_neg_integer()]}
        }
  def use_counts(interfaces, days) do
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

  # In a step of its own, or as a tool of the AI
  defp activate(%{status: "active"} = flow), do: {:ok, flow}
  defp activate(flow), do: Flows.activate_flow(flow)

  defp set_published(interface, published) do
    action = if published, do: "published", else: "unpublished"

    interface
    |> Ecto.Changeset.change(published: published)
    |> Repo.update()
    |> Audit.record("#{interface.kind}.#{action}")
  end

  defp fits(%{kind: "chat", flow: flow}) do
    case chat_problem(flow) do
      nil -> :ok
      problem -> {:error, problem}
    end
  end

  defp fits(_form), do: :ok
end

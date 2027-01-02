defmodule Blackboex.Interfaces.Conversations do
  @moduledoc """
  The conversations of a chat. Each message of a person is an execution of the flow, which gets
  the message and the history, and what the flow gives is the answer. So a conversation is only
  the executions with the same `conversation_id`: a `turn` is one of them.

  An answer that uses documents has a number after each thing that comes from one, and `sources`
  says which document each number is.
  """

  alias Blackboex.Accounts.User
  alias Blackboex.Files
  alias Blackboex.Files.Upload
  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.FlowExecutor.Ai.Writing
  alias Blackboex.FlowExecutor.SchemaValidator
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Interfaces.Entry
  alias Blackboex.Interfaces.Interface
  alias Blackboex.Interfaces.InterfaceQueries
  alias Blackboex.Interfaces.Result
  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Sources
  alias Blackboex.Repo

  @max_length 4_000
  # What a person sees when they come back, and what the flow gets
  @max_turns 100
  @max_history 20
  @max_files 5

  @typedoc "What a person sends: a text, some files, or the two."
  @type message :: %{text: String.t(), uploads: [Upload.t()]}

  @type problem ::
          :closed | :limit | :busy | :empty | :too_long | :too_many_files | {:file, String.t()}

  @type turn :: %{
          id: Ecto.UUID.t(),
          message: String.t(),
          files: [Files.ref()],
          from: String.t() | nil,
          at: DateTime.t(),
          result: Result.t(),
          sources: [Sources.source()]
        }

  @type summary :: %{
          id: Ecto.UUID.t(),
          message: String.t(),
          from: String.t() | nil,
          turns: pos_integer(),
          status: String.t(),
          last_at: DateTime.t()
        }

  @spec max_length() :: pos_integer()
  def max_length, do: @max_length

  @spec max_files() :: pos_integer()
  def max_files, do: @max_files

  @doc "Why a chat cannot use the flow, for its author. A chat only gives the message."
  @spec problem(Flow.t()) :: String.t() | nil
  def problem(flow) do
    case SchemaValidator.validate_payload(sample(), Flows.payload_schema(flow)) do
      {:ok, _input} ->
        nil

      {:error, [%{field: field, message: message} | _]} ->
        "A chat only gives the text of the person, in the field message, and their files. " <>
          "In the Start step, #{field} #{message}."
    end
  end

  @doc "A conversation that does not exist, or is of another person, starts as a new one."
  @spec send_message(Interface.t(), String.t() | nil, message(), User.t() | nil) ::
          {:ok, Ecto.UUID.t()} | {:error, problem()}
  def send_message(chat, conversation_id, message, user) do
    with {:ok, message} <- check(message),
         {:ok, %{execution_id: id}} <-
           Entry.start(chat, user, &prepare(&1, conversation_id, message, user)) do
      {:ok, Repo.get!(FlowExecution, id).conversation_id}
    end
  end

  @doc "For who opens the page: nothing when it is the conversation of another person."
  @spec turns_of(Interface.t(), String.t() | nil, User.t() | nil) :: [turn()]
  def turns_of(chat, conversation_id, user),
    do: chat |> visible(conversation_id, user) |> with_sources()

  @spec follow(Ecto.UUID.t()) :: :ok | {:error, term()}
  defdelegate follow(turn_id), to: Writing, as: :subscribe

  @doc "Oldest first. Only the last #{@max_turns}."
  @spec turns(Interface.t(), String.t() | nil) :: [turn()]
  def turns(chat, conversation_id), do: chat |> load(conversation_id) |> with_sources()

  @doc "The last ones that changed first. Options: `:limit` and `:offset`."
  @spec list(Interface.t(), keyword()) :: [summary()]
  def list(chat, opts) do
    chat.id
    |> InterfaceQueries.conversations()
    |> InterfaceQueries.page(Keyword.get(opts, :limit, 50), Keyword.get(opts, :offset, 0))
    |> Repo.all()
  end

  @spec count(Interface.t()) :: non_neg_integer()
  def count(chat), do: chat.id |> InterfaceQueries.conversation_count() |> Repo.one()

  # ── Private ──────────────────────────────────────────────────

  defp visible(chat, conversation_id, user) do
    turns = load(chat, conversation_id)

    if chat.access == "public" or Enum.all?(turns, &(user != nil and &1.from == user.email)),
      do: turns,
      else: []
  end

  defp load(chat, conversation_id) do
    case Ecto.UUID.cast(conversation_id) do
      {:ok, id} ->
        chat.id
        |> InterfaceQueries.executions()
        |> InterfaceQueries.in_conversation(id)
        |> InterfaceQueries.page(@max_turns, 0)
        |> Repo.all()
        |> Enum.reverse()
        |> Enum.map(&turn/1)

      :error ->
        []
    end
  end

  # Only the answers that say where something comes from need the searches of their flow
  defp with_sources(turns) do
    found = FlowExecutions.found(for turn <- turns, sources?(turn), do: turn.id)

    for turn <- turns do
      if sources?(turn) do
        {text, sources} =
          turn.result |> answer() |> Knowledge.cite(Knowledge.hits(found[turn.id] || []))

        %{turn | result: {:done, text}, sources: sources}
      else
        turn
      end
    end
  end

  defp sources?(%{result: result}) do
    answer = answer(result)
    answer != nil and Knowledge.sources?(answer)
  end

  defp answer({:done, output}), do: Result.text(output)
  defp answer(_no_answer), do: nil

  defp turn(execution) do
    %{
      id: execution.id,
      message: execution.input["message"],
      files: execution.input["files"] || [],
      from: execution.input["submitted_by"],
      at: execution.inserted_at,
      result: Result.of(execution),
      sources: []
    }
  end

  # PostgreSQL refuses the null character
  defp check(%{text: text, uploads: uploads}) do
    text = text |> String.replace("\0", "") |> String.trim()

    cond do
      text == "" and uploads == [] -> {:error, :empty}
      String.length(text) > @max_length -> {:error, :too_long}
      length(uploads) > @max_files -> {:error, :too_many_files}
      # A flow always gets a text, and the list of conversations shows it
      text == "" -> {:ok, %{text: Enum.map_join(uploads, ", ", &file_name/1), uploads: uploads}}
      true -> {:ok, %{text: text, uploads: uploads}}
    end
  end

  defp file_name(%Upload{name: name}), do: name
  defp file_name(_not_an_upload), do: "file"

  defp prepare(chat, conversation_id, message, user) do
    turns = visible(chat, conversation_id, user)
    id = if turns == [], do: Ecto.UUID.generate(), else: conversation_id

    cond do
      # The flow changed after the chat was published
      problem(chat.flow) -> {:error, :closed}
      message.uploads != [] and not chat.accept_files -> {:error, :closed}
      Enum.any?(turns, &(&1.result == :running)) -> {:error, :busy}
      true -> start(chat, message, turns, id, user)
    end
  end

  defp start(chat, message, turns, id, user) do
    with {:ok, files} <- Entry.new_files(chat, message.uploads, user),
         :ok <- Entry.save_files(files) do
      {:ok, input(message.text, Enum.map(files, &Files.reference/1), turns, id),
       %{conversation_id: id}}
    else
      {:error, problem} -> {:error, {:file, problem}}
    end
  end

  defp input(text, files, turns, id) do
    history = turns |> Enum.take(-@max_history) |> Enum.flat_map(&messages/1)
    %{"message" => text, "files" => files, "history" => history, "conversation_id" => id}
  end

  defp sample, do: input("Hello", [], [], Ecto.UUID.generate())

  defp messages(%{result: {:done, output}} = turn) do
    answer = Knowledge.without_sources(Result.text(output) || Jason.encode!(output))

    [
      person(turn),
      %{"role" => "assistant", "text" => answer, "files" => Files.references(output)}
    ]
  end

  defp messages(turn), do: [person(turn)]

  defp person(%{message: message, files: files}),
    do: %{"role" => "person", "text" => message, "files" => files}
end

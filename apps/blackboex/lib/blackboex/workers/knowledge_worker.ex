defmodule Blackboex.Workers.KnowledgeWorker do
  @moduledoc """
  Oban worker that reads the documents of the collections. It has two kinds of job:

  - with a `document_id`: reads that document, and tries again when the AI provider fails
  - with no args, each five minutes: reads the documents that a deploy or a crash interrupted
  """

  # A job that runs does not count: the document can change while it is read
  use Oban.Worker,
    queue: :knowledge,
    max_attempts: 5,
    unique: [period: :infinity, states: [:available, :scheduled, :retryable]]

  alias Blackboex.Knowledge

  @doc "With `in: seconds`, it waits for other changes first."
  @spec enqueue(Ecto.UUID.t(), in: pos_integer()) :: :ok
  def enqueue(document_id, opts \\ []) do
    options = if opts[:in], do: [schedule_in: opts[:in]], else: []
    {:ok, _job} = %{document_id: document_id} |> new(options) |> Oban.insert()
    :ok
  end

  @impl Oban.Worker
  @spec timeout(Oban.Job.t()) :: pos_integer()
  def timeout(_job), do: :timer.minutes(20)

  @impl Oban.Worker
  @spec perform(Oban.Job.t()) :: :ok | {:error, String.t()} | {:cancel, String.t()}
  def perform(%Oban.Job{args: %{"document_id" => id}} = job) do
    case Knowledge.index(id) do
      :ok ->
        :ok

      {:error, reason} when job.attempt < job.max_attempts ->
        Knowledge.delay(id, reason)
        {:error, reason}

      {:error, reason} ->
        Knowledge.fail(id, reason)
        {:cancel, reason}
    end
  end

  def perform(%Oban.Job{args: args}) when args == %{}, do: Knowledge.index_forgotten()
end

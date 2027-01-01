defmodule Blackboex.Agents.KickoffWorker do
  @moduledoc """
  The single Oban worker that bootstraps every agent run (replaces the per-family
  kickoff workers).

  In order: resolve the adapter, get-or-create the active conversation, create the
  run, persist the initial `user_message` event, broadcast `:agent_run_started`,
  then start the `Agents.Session`.

  A subject has one run at a time: `Agents.Engine` refuses a second one while a run did not
  end, and `unique` covers the moment before this worker creates the run. It has no limit of time:
  the database and the app can have different clocks.

  With no args, each minute, it ends the runs that a crash interrupted.

  When it cannot start, it broadcasts `:agent_run_failed`: the screen is waiting.
  """

  use Oban.Worker,
    queue: :agents,
    max_attempts: 1,
    unique: [
      keys: [:subject_id],
      period: :infinity,
      states: [:available, :scheduled, :executing, :retryable]
    ]

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.Engine
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.Topics
  alias Blackboex.Plans

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) when args == %{}, do: Engine.end_interrupted_runs()

  def perform(%Oban.Job{args: args}) do
    %{
      "adapter" => adapter_str,
      "subject_type" => subject_type_str,
      "subject_id" => subject_id,
      "organization_id" => organization_id,
      "project_id" => project_id,
      "user_id" => user_id,
      "run_type" => run_type,
      "trigger_message" => trigger_message
    } = args

    input = Map.get(args, "input", %{})

    with {:ok, adapter} <- resolve_adapter(adapter_str) do
      subject = %{
        type: adapter.subject_type(),
        id: subject_id,
        organization_id: organization_id,
        project_id: project_id
      }

      bootstrap(adapter, subject, %{
        subject_type: subject_type_str,
        user_id: user_id,
        run_type: run_type,
        trigger_message: trigger_message,
        input: input
      })
    end
  end

  defp bootstrap(adapter, subject, params) do
    with {:ok, conversation} <- AgentConversations.get_or_create_active_conversation(subject),
         {:ok, run} <- create_run(conversation, subject, params),
         {:ok, _event} <-
           AgentConversations.append_event(run, %{
             event_type: :user_message,
             role: :user,
             content: said(params)
           }) do
      Topics.broadcast(run, {
        :agent_run_started,
        %{
          run_id: run.id,
          subject_type: subject.type,
          subject_id: subject.id,
          run_type: run.run_type
        }
      })

      start_session(adapter, run)
    else
      {:error, reason} ->
        Logger.error("Failed to create agent run: #{inspect(reason)}")

        Topics.broadcast(
          %{subject_type: subject.type, subject_id: subject.id},
          {:agent_run_failed, %{run_id: nil, reason: "Agent failed to start. Please try again."}}
        )

        {:error, reason}
    end
  end

  # To approve a plan is also a message. The request is already in the chat, from the run that planned
  defp said(%{input: %{"approved_plan_id" => id}}) when is_binary(id),
    do: id |> Plans.get_plan!() |> Plans.approval_message()

  defp said(params), do: params.trigger_message

  defp create_run(conversation, subject, params) do
    AgentConversations.create_run(%{
      conversation_id: conversation.id,
      subject_type: subject.type,
      subject_id: subject.id,
      organization_id: subject.organization_id,
      project_id: subject.project_id,
      user_id: params.user_id,
      run_type: params.run_type,
      status: :pending,
      trigger_message: params.trigger_message,
      input: params.input
    })
  end

  defp start_session(adapter, run) do
    session = %Session{run_id: run.id, adapter: adapter}

    case Session.start(%{run_id: run.id, adapter: adapter}) do
      {:ok, _pid} ->
        Logger.info("Agent session started for run #{run.id} (#{run.run_type})")
        :ok

      {:error, reason} ->
        Logger.error("Failed to start agent session: #{inspect(reason)}")
        ChainRunner.handle_chain_failure(session, "Agent failed to start. Please try again.")
        {:error, reason}
    end
  end

  # Safe module resolution: the atom must already exist (compiled module) and the
  # module must implement the adapter contract. Never `String.to_atom/1`.
  defp resolve_adapter(adapter_str) do
    adapter = String.to_existing_atom(adapter_str)

    if Code.ensure_loaded?(adapter) and function_exported?(adapter, :subject_type, 0) do
      {:ok, adapter}
    else
      {:error, :unknown_adapter}
    end
  rescue
    ArgumentError -> {:error, :unknown_adapter}
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(5)
end

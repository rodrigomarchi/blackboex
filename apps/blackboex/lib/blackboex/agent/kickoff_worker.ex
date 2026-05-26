defmodule Blackboex.Agent.KickoffWorker do
  @moduledoc """
  Oban worker that creates the Conversation/Run records and starts an Agent.Session.

  This is the entry point for all agent executions — both initial generation
  and chat edits. It ensures durable state exists in the DB before starting
  the ephemeral GenServer.
  """

  use Oban.Worker,
    queue: :generation,
    max_attempts: 5,
    unique: [keys: [:api_id, :run_type], period: 30]

  require Logger

  @impl Oban.Worker
  def backoff(%Oban.Job{attempt: attempt}) do
    # Progressive backoff: 1min, 2min, 5min, 10min
    Enum.at([60, 120, 300, 600], attempt - 1, 600)
  end

  alias Blackboex.Agent.Session
  alias Blackboex.Conversations
  alias Blackboex.LogSanitizer

  @impl Oban.Worker
  def perform(%Oban.Job{args: args}) do
    %{
      "api_id" => api_id,
      "organization_id" => organization_id,
      "project_id" => project_id,
      "user_id" => user_id,
      "run_type" => run_type,
      "trigger_message" => trigger_message
    } = args

    current_code = Map.get(args, "current_code")
    current_tests = Map.get(args, "current_tests")
    pre_run_id = Map.get(args, "run_id")

    # 1. Get or create conversation
    {:ok, conversation} =
      Conversations.get_or_create_conversation(api_id, organization_id, project_id)

    # 2. Create run record, using pre-supplied run_id if provided by PlanRunnerWorker.
    {:ok, run} =
      Conversations.create_run(
        %{
          conversation_id: conversation.id,
          api_id: api_id,
          user_id: user_id,
          organization_id: organization_id,
          project_id: project_id,
          run_type: run_type,
          status: "pending",
          trigger_message: trigger_message,
          config: %{
            "max_iterations" => 15,
            "max_time_ms" => 300_000,
            "max_cost_cents" => 50
          },
          model: "claude-sonnet-4-5-20250929"
        },
        pre_run_id
      )

    # 3. Persist initial user message event
    {:ok, _event} =
      Conversations.append_event(%{
        run_id: run.id,
        conversation_id: conversation.id,
        event_type: "user_message",
        role: "user",
        content: trigger_message
      })

    # 4. Broadcast that a run is starting (LiveView subscribes to api topic)
    Phoenix.PubSub.broadcast(
      Blackboex.PubSub,
      "api:#{api_id}",
      {:agent_run_started, %{run_id: run.id, run_type: run_type}}
    )

    # 5. Start the Agent Session GenServer
    case Session.start(%{
           run_id: run.id,
           api_id: api_id,
           conversation_id: conversation.id,
           run_type: run_type,
           trigger_message: trigger_message,
           user_id: user_id,
           organization_id: organization_id,
           current_code: current_code,
           current_tests: current_tests
         }) do
      {:ok, _pid} ->
        Logger.info("Agent session started for run #{run.id} (#{run_type})")
        :ok

      {:error, reason} ->
        Logger.error(
          "Failed to start agent session for run #{run.id}: #{LogSanitizer.sanitize(reason)}"
        )

        Conversations.complete_run(run, %{
          status: "failed",
          error_summary: "Failed to start agent session. Please try again."
        })

        {:error, reason}
    end
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(7)
end

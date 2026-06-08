defmodule Blackboex.Agents.EngineIntegrationTest do
  @moduledoc """
  Validates the generic `Blackboex.Agents.*` runtime end-to-end via a stub adapter,
  independent of any concrete family. Drives the full path:

      Engine.start → :agents queue → KickoffWorker → Session → ChainRunner →
      StreamManager → AgentConversations (+ unified PubSub).

  Uses a `:playground` subject (real schema + fixture) but a stub adapter whose
  pipeline is deterministic (block-then-release), so the run lifecycle is asserted
  without flakiness and without any real LLM.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration
  @moduletag :capture_log

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Engine
  alias Blackboex.Agents.Topics
  alias Blackboex.LLM.CircuitBreaker

  defmodule StubAdapter do
    @moduledoc false
    @behaviour Blackboex.Agents.Adapter

    alias Blackboex.Playgrounds

    @impl true
    def subject_type, do: :playground

    @impl true
    def timeout_ms, do: :timer.minutes(1)

    @impl true
    def authorize(:start, %{organization: %{id: org_id}}, %Playgrounds.Playground{
          organization_id: org_id
        }),
        do: :ok

    def authorize(_, _, _), do: {:error, :unauthorized}

    @impl true
    def load_subject(run), do: Playgrounds.get_playground(run.project_id, run.subject_id)

    @impl true
    def build_run_args(_subject, _message, _opts),
      do: %{run_type: :generate, input: %{"code_before" => ""}}

    @impl true
    def run_pipeline(run, token_sink, _opts) do
      token_sink.("hello ")
      token_sink.("world")

      send(test_pid(), {:pipeline_reached, run.id, self()})

      receive do
        :release -> :ok
      after
        5_000 -> :ok
      end

      {:ok,
       %{code: "IO.puts(:ok)", summary: "done", input_tokens: 1, output_tokens: 2, cost_cents: 3}}
    end

    @impl true
    def apply_result(_run, _result), do: {:ok, :applied}

    defp test_pid, do: Application.fetch_env!(:blackboex, :agents_test_pid)
  end

  setup [:create_user_and_org]

  setup %{user: user, org: org} do
    playground = playground_fixture(%{user: user, org: org})
    scope = %{user: %{id: user.id}, organization: %{id: org.id}}

    Application.put_env(:blackboex, :agents_test_pid, self())
    on_exit(fn -> Application.delete_env(:blackboex, :agents_test_pid) end)

    %{playground: playground, scope: scope}
  end

  test "drives a run end-to-end through the generic engine", %{playground: pg, scope: scope} do
    Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:playground, pg.id))

    assert {:ok, _job} = Engine.start(StubAdapter, pg, scope, "make a thing")
    assert %{success: 1} = Oban.drain_queue(queue: :agents)

    # Kickoff wiring: subject-topic run-started + persisted conversation/run/event.
    assert_receive {:agent_run_started,
                    %{run_id: run_id, subject_type: :playground, run_type: :generate}},
                   2_000

    conversation = AgentConversations.get_active_conversation(%{type: :playground, id: pg.id})
    assert conversation != nil
    [run] = AgentConversations.list_runs(conversation.id)
    assert run.id == run_id
    assert run.run_type == :generate
    assert run.input["code_before"] == ""

    events = AgentConversations.list_events(run.id)
    assert Enum.any?(events, &(&1.event_type == :user_message and &1.sequence == 0))

    # The chain Task is now blocked inside run_pipeline; subscribe before release.
    assert_receive {:pipeline_reached, ^run_id, task_pid}, 2_000
    Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))
    send(task_pid, :release)

    assert_receive {:agent_run_completed, %{run_id: ^run_id, result: %{code: "IO.puts(:ok)"}}},
                   5_000

    completed = AgentConversations.get_run!(run_id)
    assert completed.status == :completed
    assert completed.run_summary == "done"
    assert completed.output["code"] == "IO.puts(:ok)"
    assert completed.input_tokens == 1
    assert completed.cost_cents == 3

    types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
    assert :completed in types

    conversation = AgentConversations.get_conversation(conversation.id)
    assert conversation.total_runs >= 1
  end

  test "circuit breaker open fails the run without calling the pipeline",
       %{playground: pg, scope: scope} do
    for _ <- 1..5, do: CircuitBreaker.record_failure(:anthropic)
    refute CircuitBreaker.allow?(:anthropic)

    Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:playground, pg.id))

    assert {:ok, _job} = Engine.start(StubAdapter, pg, scope, "make a thing")
    assert %{success: 1} = Oban.drain_queue(queue: :agents)

    assert_receive {:agent_run_started, %{run_id: run_id}}, 2_000
    Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))

    assert_receive {:agent_run_failed, %{run_id: ^run_id}}, 5_000
    refute_received {:pipeline_reached, ^run_id, _}

    assert AgentConversations.get_run!(run_id).status == :failed
  end

  test "rejects an unauthorized scope", %{playground: pg} do
    assert {:error, :unauthorized} =
             Engine.start(StubAdapter, pg, %{organization: %{id: Ecto.UUID.generate()}}, "x")
  end

  test "rejects a blank message", %{playground: pg, scope: scope} do
    assert {:error, :empty_message} = Engine.start(StubAdapter, pg, scope, "   ")
  end
end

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
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.Engine
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Agents.SessionRegistry
  alias Blackboex.Agents.SessionSupervisor
  alias Blackboex.Agents.Topics
  alias Blackboex.LLM
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.Plans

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
    def run_pipeline(run, token_sink, opts) do
      opts[:on_usage].(%{input_tokens: 1, output_tokens: 2, cost_micros: 3})
      token_sink.("hello ")
      token_sink.("world")

      send(test_pid(), {:pipeline_reached, run.id, self()})
      send(test_pid(), {:pipeline_opts, opts})

      receive do
        :release -> {:ok, %{code: "IO.puts(:ok)", summary: "done"}}
        {:release, result} -> result
        :crash -> raise "a bug with a secret"
      after
        5_000 -> {:error, "nobody released the pipeline"}
      end
    end

    @impl true
    def apply_result(_run, _result), do: {:ok, :applied}

    @impl true
    def supports_planning?, do: true

    @impl true
    def plan_pipeline(run, token_sink, _opts) do
      token_sink.("planning ")
      token_sink.("the work")

      send(test_pid(), {:plan_pipeline_reached, run.id, self()})

      receive do
        :release -> :ok
      after
        5_000 -> :ok
      end

      {:ok,
       %{
         title: "Stub Plan",
         markdown: "# Stub Plan\n\n- [ ] step one\n",
         summary: "drafted",
         steps: [%{title: "step one", acceptance_criteria: ["does the thing"]}]
       }}
    end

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
    Topics.subscribe(:playground, pg.id)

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
    send(task_pid, :release)

    assert_receive {:agent_run_completed, %{run_id: ^run_id, result: %{code: "IO.puts(:ok)"}}},
                   5_000

    completed = AgentConversations.get_run!(run_id)
    assert completed.status == :completed
    assert completed.run_summary == "done"
    assert completed.output["code"] == "IO.puts(:ok)"
    assert completed.input_tokens == 1
    assert completed.cost_micros == 3

    types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
    assert :completed in types

    conversation = AgentConversations.get_conversation(conversation.id)
    assert conversation.total_runs >= 1
  end

  test "circuit breaker open fails the run without calling the pipeline",
       %{playground: pg, scope: scope} do
    for _ <- 1..5, do: CircuitBreaker.record_failure({pg.project_id, :mock})
    refute LLM.available?(pg.project_id)

    Topics.subscribe(:playground, pg.id)

    assert {:ok, _job} = Engine.start(StubAdapter, pg, scope, "make a thing")
    assert %{success: 1} = Oban.drain_queue(queue: :agents)

    assert_receive {:agent_run_started, %{run_id: run_id}}, 2_000

    assert_receive {:agent_run_failed, %{run_id: ^run_id}}, 5_000
    refute_received {:pipeline_reached, ^run_id, _}

    assert AgentConversations.get_run!(run_id).status == :failed
  end

  test "plan mode drafts a reviewable plan without touching the artifact",
       %{playground: pg, scope: scope} do
    Topics.subscribe(:playground, pg.id)

    assert {:ok, _job} = Engine.start(StubAdapter, pg, scope, "plan the work", mode: :plan)
    assert %{success: 1} = Oban.drain_queue(queue: :agents)

    assert_receive {:agent_run_started, %{run_id: run_id, run_type: :plan}}, 2_000

    assert_receive {:plan_pipeline_reached, ^run_id, task_pid}, 2_000
    send(task_pid, :release)

    assert_receive {:agent_run_completed,
                    %{run_id: ^run_id, result: %{kind: :plan, plan_id: plan_id}}},
                   5_000

    plan = Plans.get_plan!(plan_id)
    assert plan.subject_type == :playground
    assert plan.subject_id == pg.id
    assert plan.status == "draft"
    assert plan.run_id == run_id

    assert [%{title: "step one", acceptance_criteria: ["does the thing"]}] =
             Repo.preload(plan, :tasks).tasks

    types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
    assert :plan_drafted in types

    # The artifact is untouched by a plan run.
    assert Blackboex.Playgrounds.get_playground(pg.project_id, pg.id).code == pg.code
  end

  test "plan mode is rejected for an adapter that does not support planning",
       %{playground: pg, scope: scope} do
    defmodule NoPlanAdapter do
      @moduledoc false
      @behaviour Blackboex.Agents.Adapter
      alias Blackboex.Playgrounds

      def subject_type, do: :playground
      def timeout_ms, do: 1_000
      def authorize(:start, _scope, _subject), do: :ok
      def load_subject(run), do: Playgrounds.get_playground(run.project_id, run.subject_id)
      def build_run_args(_s, _m, _o), do: %{run_type: :generate, input: %{}}
      def run_pipeline(_run, _sink, _opts), do: {:ok, %{summary: "x"}}
      def apply_result(_run, _result), do: {:ok, :applied}
    end

    assert {:error, :planning_unsupported} =
             Engine.start(NoPlanAdapter, pg, scope, "plan it", mode: :plan)
  end

  test "approve_and_execute approves a leaf plan and enqueues the execute run carrying it",
       %{playground: pg, scope: scope, user: user} do
    test = self()
    Mox.set_mox_global()

    Mox.stub(LLM.ClientMock, :stream_text, fn prompt, _opts ->
      send(test, {:prompt, prompt})
      {:error, :timeout}
    end)

    plan = plan_fixture(%{subject: %{type: :playground, id: pg.id, project_id: pg.project_id}})

    assert {:ok, approved, _job} = Engine.approve_and_execute(plan, scope, user)
    assert approved.status == "approved"

    assert [job] = all_enqueued(worker: KickoffWorker)
    assert job.args["run_type"] in ["generate", "edit"]
    assert job.args["input"]["approved_plan_id"] == plan.id
    assert job.args["subject_id"] == pg.id

    # The model reads the plan, and not only its title
    assert %{success: 1} = Oban.drain_queue(queue: :agents)
    assert_receive {:prompt, prompt}, 2_000
    assert prompt =~ plan.markdown_body

    # The chat and the next requests know what was approved
    subject = %{
      type: :playground,
      id: pg.id,
      organization_id: pg.organization_id,
      project_id: pg.project_id
    }

    assert [%{role: "user", content: said}] = AgentConversations.thread_history(subject)
    assert said == Plans.approval_message(approved)
  end

  test "approve_and_execute is atomic — a conflicting enqueue rolls back the approval",
       %{playground: pg, scope: scope, user: user} do
    # A run is already in flight for this subject (unique [subject_id]).
    assert {:ok, _job} = Blackboex.PlaygroundAgent.start(pg, scope, "first")

    plan = plan_fixture(%{subject: %{type: :playground, id: pg.id, project_id: pg.project_id}})

    assert {:error, :agent_busy} = Engine.approve_and_execute(plan, scope, user)

    # The plan must NOT be stranded :approved holding the active slot — it stays a
    # discardable draft so the user can retry.
    assert Plans.get_plan!(plan.id).status == "draft"
  end

  describe "a run always ends" do
    setup %{playground: pg} do
      Topics.subscribe(:playground, pg.id)
    end

    test "cancel stops the work of the agent", %{playground: pg, scope: scope} do
      {run, task_pid} = start_blocked_run(pg, scope)
      ref = Process.monitor(task_pid)

      assert {:ok, %{status: :cancelled}} = Engine.cancel(run)
      assert_receive {:DOWN, ^ref, :process, ^task_pid, _reason}, 2_000
      assert AgentConversations.get_run!(run.id).status == :cancelled
    end

    test "a deploy that stops the session ends the run", %{playground: pg, scope: scope} do
      {%{id: run_id}, _task_pid} = start_blocked_run(pg, scope)
      [{session, _value}] = Registry.lookup(SessionRegistry, run_id)

      :ok = DynamicSupervisor.terminate_child(SessionSupervisor, session)

      assert_receive {:agent_run_failed,
                      %{run_id: ^run_id, reason: "The agent was interrupted" <> _}}

      assert AgentConversations.get_run!(run_id).status == :failed
    end

    test "the job of each minute ends the runs of a machine that died", %{playground: pg} do
      %{id: dead_id} = dead = agent_run_fixture(%{subject_type: :playground, playground: pg})
      {:ok, _} = AgentConversations.mark_run_running(dead)
      live = agent_run_fixture(%{subject_type: :playground})
      long_ago = DateTime.add(DateTime.utc_now(), -31, :minute)
      Repo.update_all(where(AgentRun, id: ^dead_id), set: [updated_at: long_ago])

      assert :ok = perform_job(KickoffWorker, %{})

      assert_receive {:agent_run_failed, %{run_id: ^dead_id}}
      assert AgentConversations.get_run!(dead_id).status == :failed
      assert AgentConversations.get_run!(live.id).status == :pending
    end

    test "the screen knows when the run could not be created", %{playground: pg, scope: scope} do
      {:ok, job} = Engine.start(StubAdapter, pg, scope, "make a thing")

      assert {:error, _reason} = perform_job(KickoffWorker, %{job.args | "user_id" => -1})
      assert_receive {:agent_run_failed, %{run_id: nil, reason: "Agent failed to start" <> _}}
    end

    test "a subject has one run at a time, and is free when it ends",
         %{playground: pg, scope: scope} do
      {run, _task_pid} = start_blocked_run(pg, scope)
      assert {:error, :agent_busy} = Engine.start(StubAdapter, pg, scope, "another thing")

      {:ok, _} = Engine.cancel(run)
      assert {:ok, _job} = Engine.start(StubAdapter, pg, scope, "another thing")
    end

    test "code that was ready survives what stops the run", %{playground: pg, scope: scope} do
      for stop <- [
            &send(&1, {:release, {:error, "The provider is gone"}}),
            &send(&1, :crash),
            fn _task ->
              [{session, _value}] = Registry.lookup(SessionRegistry, Process.get(:run_id))
              send(session, :task_timeout)
            end
          ] do
        {%{id: run_id}, task_pid} = start_blocked_run(pg, scope)
        Process.put(:run_id, run_id)
        assert_receive {:pipeline_opts, opts}
        opts[:on_partial].(%{code: "IO.puts(:half)"})
        stop.(task_pid)

        assert_receive {:agent_run_completed, %{run_id: ^run_id, result: result}}, 2_000
        assert %{code: "IO.puts(:half)", partial: true, summary: "Partial result" <> _} = result
        refute result.summary =~ "secret"

        run = AgentConversations.get_run!(run_id)
        assert {run.status, run.cost_micros} == {:completed, 3}
      end
    end

    test "a run that was cancelled gives nothing", %{playground: pg, scope: scope} do
      {%{id: run_id} = run, _task_pid} = start_blocked_run(pg, scope)
      assert_receive {:pipeline_opts, opts}
      opts[:on_partial].(%{code: "IO.puts(:half)"})
      {:ok, _} = Engine.cancel(run)
      refute_receive {:agent_run_completed, %{run_id: ^run_id}}, 100
    end

    test "a run that failed also says what it cost", %{playground: pg, scope: scope} do
      {%{id: run_id}, task_pid} = start_blocked_run(pg, scope)
      send(task_pid, {:release, {:error, "No"}})
      assert_receive {:agent_run_failed, %{run_id: ^run_id, reason: "No"}}, 2_000
      assert %{cost_micros: 3, input_tokens: 1} = AgentConversations.get_run!(run_id)
    end

    test "a request that waits is the only one, for any time and in any clock",
         %{playground: pg, scope: scope} do
      {:ok, job} = Engine.start(StubAdapter, pg, scope, "make a thing")
      an_hour_ago = DateTime.add(DateTime.utc_now(), -1, :hour)
      Repo.update_all(where(Oban.Job, id: ^job.id), set: [inserted_at: an_hour_ago])

      assert {:error, :agent_busy} = Engine.start(StubAdapter, pg, scope, "another thing")
    end

    defp start_blocked_run(pg, scope) do
      {:ok, _job} = Engine.start(StubAdapter, pg, scope, "make a thing")
      assert %{success: 1} = Oban.drain_queue(queue: :agents)
      assert_receive {:pipeline_reached, run_id, task_pid}, 2_000
      {AgentConversations.get_run!(run_id), task_pid}
    end
  end

  test "rejects an unauthorized scope", %{playground: pg} do
    assert {:error, :unauthorized} =
             Engine.start(StubAdapter, pg, %{organization: %{id: Ecto.UUID.generate()}}, "x")
  end

  test "rejects a blank message", %{playground: pg, scope: scope} do
    assert {:error, :empty_message} = Engine.start(StubAdapter, pg, scope, "   ")
  end
end

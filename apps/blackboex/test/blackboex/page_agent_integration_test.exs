defmodule Blackboex.PageAgentIntegrationTest do
  @moduledoc """
  End-to-end characterization of the Page family on the unified
  `Blackboex.Agents` runtime: `PageAgent.start/3 → :agents queue →
  Agents.Session → Agents.ChainRunner → Adapters.Page (real ContentPipeline)
  → AgentConversations + Page.content`. The LLM is stubbed at the client layer.
  """
  use Blackboex.DataCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :integration
  @moduletag :capture_log

  import Mox

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Adapters.Page, as: PageAdapter
  alias Blackboex.Agents.ChainRunner
  alias Blackboex.Agents.Session
  alias Blackboex.Agents.Topics
  alias Blackboex.ArtifactProposals
  alias Blackboex.LLM.Usage
  alias Blackboex.PageAgent
  alias Blackboex.Pages
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle

  setup :set_mox_global

  defp page_subject(page) do
    %{
      type: :page,
      id: page.id,
      organization_id: page.organization_id,
      project_id: page.project_id
    }
  end

  # Builds a running page-subject run via the unified facade (public API).
  defp running_run(page, user, attrs \\ %{}) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(page_subject(page))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :page,
            subject_id: page.id,
            organization_id: page.organization_id,
            project_id: page.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "edit it",
            input: %{}
          },
          attrs
        )
      )

    {:ok, _} = AgentConversations.mark_run_running(run)
    {conv, AgentConversations.get_run!(run.id)}
  end

  defp session(run), do: %Session{run_id: run.id, adapter: PageAdapter}

  defp stream_response(content, usage) do
    {:ok, metadata_handle} = MetadataHandle.start_link(fn -> %{usage: usage} end)

    %StreamResponse{
      stream: [StreamChunk.text(content)],
      metadata_handle: metadata_handle,
      cancel: fn -> :ok end,
      model: nil,
      context: nil
    }
  end

  describe "PageAgent.start/3" do
    setup [:create_user_and_org]

    test "enqueues the unified Agents.KickoffWorker with page subject args (edit)",
         %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org, content: "# existing"})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{worker: "Blackboex.Agents.KickoffWorker", args: args}} =
               PageAgent.start(page, scope, "  rewrite  ")

      assert args["subject_type"] == "page"
      assert args["subject_id"] == page.id
      assert args["run_type"] == "edit"
      assert args["trigger_message"] == "rewrite"
      assert args["adapter"] == "Elixir.Blackboex.Agents.Adapters.Page"
    end

    test "picks generate when the page content is empty", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org, content: ""})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{args: args}} = PageAgent.start(page, scope, "write something")
      assert args["run_type"] == "generate"
    end

    test "rejects empty / invalid / oversized messages", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:error, :empty_message} = PageAgent.start(page, scope, "   ")
      assert {:error, :invalid_message} = PageAgent.start(page, scope, nil)

      assert {:error, :message_too_long} =
               PageAgent.start(page, scope, String.duplicate("a", 10_001))
    end

    test "rejects pages outside the scope org and missing user", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org})
      other_org = org_fixture(%{user: user})

      assert {:error, :unauthorized} =
               PageAgent.start(page, %{user: user, organization: other_org}, "edit")

      assert {:error, :unauthorized} = PageAgent.start(page, %{organization: org}, "edit")
      refute_enqueued(worker: Blackboex.Agents.KickoffWorker)
    end

    test "second concurrent start returns :agent_busy", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org})
      scope = %{user: user, organization: org}

      assert {:ok, %Oban.Job{}} = PageAgent.start(page, scope, "first")
      assert {:error, :agent_busy} = PageAgent.start(page, scope, "second")
    end
  end

  describe "end-to-end happy path" do
    setup [:create_user_and_org]

    test "start → drain → proposal accepted → content applied + run completed + broadcast", %{
      user: user,
      org: org
    } do
      page = page_fixture(%{user: user, org: org, content: "# old"})
      scope = %{user: user, organization: org}
      test_pid = self()

      canned = """
      Here is the content:
      ~~~markdown
      # AI Title

      Paragraph generated by the agent.
      ~~~
      Summary: initial draft
      """

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _prompt, _opts ->
        send(test_pid, {:llm_reached, self()})

        receive do
          :release -> :ok
        after
          5_000 -> :ok
        end

        {:ok, stream_response(canned, %{input_tokens: 12, output_tokens: 34, cost_cents: 7})}
      end)

      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.subject_topic(:page, page.id))

      assert {:ok, _job} = PageAgent.start(page, scope, "write intro")
      assert %{success: 1} = Oban.drain_queue(queue: :agents)

      assert_receive {:agent_run_started, %{run_id: run_id, run_type: :edit}}, 2_000
      assert_receive {:llm_reached, llm_pid}, 2_000
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run_id))
      send(llm_pid, :release)

      assert_receive {:agent_run_completed,
                      %{run_id: ^run_id, result: %{content: content, proposal_id: proposal_id}}},
                     5_000

      assert content =~ "# AI Title"

      proposal = ArtifactProposals.get_proposal(org.id, proposal_id)
      assert proposal.status == "pending"
      assert proposal.payload["content"] =~ "# AI Title"

      unchanged = Pages.get_page(page.project_id, page.id)
      assert unchanged.content == "# old"

      assert {:ok, %{page: accepted_page}} =
               ArtifactProposals.accept_proposal(org.id, proposal.id, %{user_id: user.id})

      assert accepted_page.content =~ "# AI Title"

      updated = Pages.get_page(page.project_id, page.id)
      assert updated.content =~ "# AI Title"
      assert updated.content =~ "Paragraph generated by the agent."

      completed = AgentConversations.get_run!(run_id)
      assert completed.status == :completed
      assert completed.output["content"] =~ "# AI Title"
      assert completed.run_summary == "initial draft"
      assert completed.cost_cents == 7

      types = run_id |> AgentConversations.list_events() |> Enum.map(& &1.event_type)
      assert :user_message in types
      assert :completed in types

      assert Repo.get_by!(Usage, operation: "page_agent", project_id: page.project_id).cost_cents ==
               7
    end
  end

  describe "Agents.ChainRunner with the Page adapter" do
    setup [:create_user_and_org]

    test "no markdown block → failed run + :agent_run_failed", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org, content: ""})
      {_conv, run} = running_run(page, user, %{run_type: :generate})
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      stub(Blackboex.LLM.ClientMock, :stream_text, fn _p, _o ->
        {:ok,
         stream_response("only prose, no fence", %{
           input_tokens: 1,
           output_tokens: 1,
           cost_cents: 0
         })}
      end)

      assert {:error, reason} = ChainRunner.run_chain(session(run))
      assert reason =~ "markdown block"

      :ok = ChainRunner.handle_chain_failure(session(run), reason)

      assert AgentConversations.get_run!(run.id).status == :failed
      assert_receive {:agent_run_failed, %{reason: r}}, 500
      assert r =~ "markdown block"
    end

    test "late success does not apply content after cancellation", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org, content: "# original"})
      {_conv, run} = running_run(page, user)
      {:ok, _} = AgentConversations.cancel_run(run)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      :ok =
        ChainRunner.handle_chain_success(session(run), %{
          content: "# changed",
          summary: "changed",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      assert Pages.get_page(page.project_id, page.id).content == "# original"
      assert AgentConversations.get_run!(run.id).status == :cancelled
      refute_receive {:agent_run_completed, _}, 100
    end

    test "apply_result failure surfaces a generic user-facing error", %{user: user, org: org} do
      page = page_fixture(%{user: user, org: org})
      {_conv, run} = running_run(page, user)
      Phoenix.PubSub.subscribe(Blackboex.PubSub, Topics.run_topic(run.id))

      :ok =
        ChainRunner.handle_chain_success(session(run), %{
          content: String.duplicate("x", 1_048_577),
          summary: "too large",
          input_tokens: 1,
          output_tokens: 1,
          cost_cents: 0
        })

      failed = AgentConversations.get_run!(run.id)
      assert failed.status == :failed
      assert failed.error_message == "Failed to apply the generated result."
      assert_receive {:agent_run_failed, %{reason: "Failed to apply the generated result."}}, 500
    end
  end
end

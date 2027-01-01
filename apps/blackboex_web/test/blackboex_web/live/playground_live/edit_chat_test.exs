defmodule BlackboexWeb.PlaygroundLive.EditChatTest do
  use BlackboexWeb.ConnCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Playgrounds

  @moduletag :liveview

  setup :register_and_log_in_user

  setup %{user: user} do
    org = org_fixture(%{user: user})
    project = project_fixture(%{user: user, org: org})

    playground =
      playground_fixture(%{user: user, org: org, project: project, name: "Chat Playground"})

    %{org: org, project: project, playground: playground}
  end

  defp edit_path(org, project, playground) do
    ~p"/orgs/#{org.slug}/projects/#{project.slug}/playgrounds/#{playground.slug}/edit"
  end

  defp playground_subject(pg) do
    %{
      type: :playground,
      id: pg.id,
      organization_id: pg.organization_id,
      project_id: pg.project_id
    }
  end

  # Seeds an active playground conversation + run via the unified facade.
  defp seed_active_run(playground, user, run_attrs \\ %{}) do
    {:ok, conv} =
      AgentConversations.get_or_create_active_conversation(playground_subject(playground))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :playground,
            subject_id: playground.id,
            organization_id: playground.organization_id,
            project_id: playground.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "old request",
            input: %{"code_before" => ""}
          },
          run_attrs
        )
      )

    {conv, run}
  end

  describe "bottom panel tabs" do
    test "defaults to Output tab and hides the chat textarea",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      html = render(view)
      assert html =~ "Output"
      assert html =~ "Chat"
      refute html =~ ~s(name="message")
    end

    test "switches to Chat tab, rendering the chat input",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      html =
        view
        |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
        |> render_click()

      assert html =~ ~s(name="message")
      assert html =~ "Ask the agent"
    end
  end

  describe "run" do
    test "shows the output, also from the chat",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, playground} = Playgrounds.update_playground(playground, %{code: "1 + 1"})
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      html = render_click(view, "run")
      assert html =~ "Executing..."
    end
  end

  describe "send_chat" do
    test "empty message is a no-op",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      refute render_submit(form(view, "form[phx-submit='send_chat']"), %{message: "   "}) =~
               "class=\"flex justify-end\""

      assert Playgrounds.get_playground(project.id, playground.id).code == playground.code
    end

    test "valid message enqueues the unified KickoffWorker and appends user message",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      html =
        view
        |> form("form[phx-submit='send_chat']", %{message: "write hello"})
        |> render_submit()

      assert html =~ "write hello"
      assert html =~ "Agent thinking"

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => playground.id, "trigger_message" => "write hello"}
      )
    end

    test "busy agent response shows stable message",
         %{conn: conn, org: org, project: project, playground: playground, user: user} do
      scope = %{user: user, organization: org}
      assert {:ok, %Oban.Job{}} = Blackboex.PlaygroundAgent.start(playground, scope, "first")

      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      html =
        view
        |> form("form[phx-submit='send_chat']", %{message: "second"})
        |> render_submit()

      assert html =~ "A request is already in progress"
      refute html =~ ":agent_busy"
    end

    test "oversized message shows stable message",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      html =
        view
        |> form("form[phx-submit='send_chat']", %{message: String.duplicate("a", 10_001)})
        |> render_submit()

      assert html =~ "Message is too long"
      refute html =~ ":message_too_long"
    end
  end

  describe "plan-first mode" do
    defp open_chat(view) do
      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()
    end

    test "toggling plan-first flips the composer toggle",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      assert open_chat(view) =~ "Plan first: off"

      html = view |> element(~s(button[phx-click="toggle_plan_first"])) |> render_click()
      assert html =~ "Plan first: on"
    end

    test "a plan-first send enqueues a :plan run",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      open_chat(view)
      view |> element(~s(button[phx-click="toggle_plan_first"])) |> render_click()

      view |> form("form[phx-submit='send_chat']", %{message: "plan this"}) |> render_submit()

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => playground.id, "run_type" => "plan"}
      )
    end

    test "a drafted plan renders the review card and approving enqueues the execute run",
         %{conn: conn, org: org, project: project, playground: playground} do
      plan =
        plan_fixture(%{
          subject: %{type: :playground, id: playground.id, project_id: playground.project_id},
          title: "Refactor with pipes",
          markdown_body: "1. **Pipe the chain**"
        })

      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      open_chat(view)

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :plan}})

      send(
        view.pid,
        {:agent_run_completed,
         %{
           run_id: run_id,
           result: %{kind: :plan, plan_id: plan.id}
         }}
      )

      html = render(view)
      assert html =~ ~s(data-role="plan-review-card")
      assert html =~ "Refactor with pipes"
      assert html =~ "Pipe the chain"

      html = view |> element(~s(button[phx-click="approve_plan"])) |> render_click()
      refute html =~ ~s(data-role="plan-review-card")

      assert Blackboex.Plans.get_plan!(plan.id).status == "approved"
      assert_enqueued(worker: KickoffWorker, args: %{"subject_id" => playground.id})
    end

    test "discarding a drafted plan clears the card and deletes the draft row",
         %{conn: conn, org: org, project: project, playground: playground} do
      plan =
        plan_fixture(%{
          subject: %{type: :playground, id: playground.id, project_id: playground.project_id},
          title: "Throwaway"
        })

      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      open_chat(view)

      assert render(view) =~ ~s(data-role="plan-review-card")

      html = view |> element(~s(button[phx-click="discard_plan"])) |> render_click()
      refute html =~ ~s(data-role="plan-review-card")
      assert html =~ "Plan first: off"
      assert html =~ "The plan was discarded."

      # The discarded draft is removed — no orphaned rows accumulate.
      assert_raise Ecto.NoResultsError, fn -> Blackboex.Plans.get_plan!(plan.id) end
    end
  end

  describe "agent PubSub events" do
    test "agent_run_started → shows thinking state",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      assert render(view) =~ "Agent thinking"
    end

    test "agent_delta updates the streaming code block",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})
      send(view.pid, {:agent_delta, %{kind: :code, delta: "IO.puts(\"oi\")", run_id: run_id}})

      html = render(view)
      assert html =~ "Streaming"
      assert html =~ "IO.puts"
    end

    test "agent_run_completed reloads playground, appends assistant message, pushes set_value",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, pg} = Playgrounds.update_playground(playground, %{code: "old"})
      {:ok, view, _} = live(conn, edit_path(org, project, pg))

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      new_code = "IO.puts(:hello)"
      # ChainRunner persists the edit BEFORE broadcasting, so mirror that here.
      {:ok, _} = Playgrounds.record_ai_edit(pg, new_code, pg.code)

      send(
        view.pid,
        {:agent_run_completed,
         %{run_id: run_id, result: %{code: new_code, summary: "escreve hello"}}}
      )

      html = render(view)
      assert html =~ "escreve hello"
      refute html =~ "Agent thinking"

      reloaded = Playgrounds.get_playground(project.id, pg.id)
      assert reloaded.code == new_code
    end

    test "the answer to a question changes nothing",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      send(view.pid, {:agent_run_started, %{run_id: "a", run_type: :edit}})

      result = %{kind: :explain, summary: "It adds **two** numbers."}
      send(view.pid, {:agent_run_completed, %{run_id: "a", result: result}})

      assert render(view) =~ "<strong>two</strong>"
      refute has_element?(view, ~s([data-role="artifact-review-bar"]))
    end

    test "the review shows the lines that change, or the whole code, and the chat the decision",
         %{conn: conn, org: org, project: project, playground: playground, user: user} do
      {:ok, pg} = Playgrounds.update_playground(playground, %{code: "x = 1\ny = 2"})
      {_conv, run} = seed_active_run(pg, user)
      {:ok, _} = AgentConversations.mark_run_running(run)

      {:ok, view, _} = live(conn, edit_path(org, project, pg))
      assert has_element?(view, "#playground-code-editor")

      payload = %{"code" => "x = 1\ny = 3", "code_before" => pg.code}
      {:ok, proposal} = Blackboex.ArtifactProposals.propose_for_run(pg, run, payload)
      result = Map.merge(proposal, %{code: payload["code"], summary: "y is 3"})
      send(view.pid, {:agent_run_completed, %{run_id: run.id, result: result}})

      assert has_element?(view, ~s(#playground-changes [data-change="ins"]), "y = 3")
      refute has_element?(view, "#playground-code-editor")

      view |> element(~s(button[phx-click="toggle_changes"])) |> render_click()
      assert has_element?(view, "#playground-code-editor")

      html = view |> element(~s(button[phx-click="accept_proposal"])) |> render_click()
      assert html =~ "The change was accepted."
      assert Playgrounds.get_playground(project.id, pg.id).code == "x = 1\ny = 3"
      assert has_element?(view, "#playground-code-editor")

      # The code of before is in the history, and can come back
      view |> element("#history-sidebar [phx-click]", "Before the AI") |> render_click()

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="output"]))
      |> render_click()

      view |> element(~s(button[phx-click="restore_code"])) |> render_click()
      assert_push_event(view, "playground_editor:set_value", %{code: "x = 1\ny = 2"})
      refute has_element?(view, ~s(button[phx-click="restore_code"]))
    end

    test "new_chat archives the active conversation and clears chat_messages",
         %{conn: conn, org: org, project: project, playground: playground, user: user} do
      {conv, run} = seed_active_run(playground, user)

      {:ok, _} =
        AgentConversations.append_event(run, %{event_type: :user_message, content: "old request"})

      {:ok, _} = AgentConversations.complete_run(run, %{})

      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      html =
        view
        |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
        |> render_click()

      assert html =~ "old request"

      html =
        view
        |> element(~s(button[phx-click="new_chat"]))
        |> render_click()

      refute html =~ "old request"
      assert html =~ "Ask the agent"

      assert AgentConversations.get_conversation(conv.id).status == :archived

      active = AgentConversations.get_active_conversation(playground_subject(playground))
      assert active != nil
      assert active.id != conv.id
    end

    test "new_chat is blocked while a run is loading",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      view
      |> element(~s(button[phx-click="switch_bottom_tab"][phx-value-tab="chat"]))
      |> render_click()

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      html = render(view)
      assert html =~ ~s(phx-click="new_chat")
      assert html =~ "disabled"
    end

    test "agent_run_failed appends system message and flashes error",
         %{conn: conn, org: org, project: project, playground: playground} do
      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})
      send(view.pid, {:agent_run_failed, %{reason: "LLM failed", run_id: run_id}})

      html = render(view)
      assert html =~ "Agent failed: LLM failed"
    end

    test "cancel_chat cancels the active durable run and shows a stable message",
         %{conn: conn, org: org, project: project, playground: playground, user: user} do
      {_conv, run} = seed_active_run(playground, user)
      {:ok, _} = AgentConversations.mark_run_running(run)

      {:ok, view, _} = live(conn, edit_path(org, project, playground))

      send(view.pid, {:agent_run_started, %{run_id: run.id, run_type: :edit}})

      assert render(view) =~ "Agent thinking"
      assert has_element?(view, ~s(button[phx-click="cancel_chat"]))

      html =
        view
        |> element(~s(button[phx-click="cancel_chat"]))
        |> render_click()

      refute html =~ "Agent thinking"
      assert html =~ "Agent run canceled."
      assert AgentConversations.get_run!(run.id).status == :cancelled

      # Also after the page is opened again
      {:ok, view, _} = live(conn, edit_path(org, project, playground))
      open_chat(view)
      assert render(view) =~ "Agent run canceled."
    end
  end
end

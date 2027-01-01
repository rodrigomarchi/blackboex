defmodule BlackboexWeb.PageLive.EditChatTest do
  use BlackboexWeb.ConnCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :liveview

  # The LiveView logs warnings on simulated :agent_run_failed broadcasts; capture
  # so the suite output is clean.
  @moduletag :capture_log

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Pages

  setup :register_and_log_in_user

  setup %{user: user} do
    org = org_fixture(%{user: user})
    project = project_fixture(%{user: user, org: org})
    page = page_fixture(%{user: user, org: org, project: project, title: "My Page"})
    %{org: org, project: project, page: page}
  end

  defp edit_path(org, project, page) do
    ~p"/orgs/#{org.slug}/projects/#{project.slug}/pages/#{page.slug}/edit"
  end

  defp open_chat(view) do
    view
    |> element(~s(button[phx-click="toggle_chat"]))
    |> render_click()
  end

  defp page_subject(page) do
    %{
      type: :page,
      id: page.id,
      organization_id: page.organization_id,
      project_id: page.project_id
    }
  end

  # Seeds an active page conversation + run via the unified facade.
  defp seed_active_run(page, user, run_attrs \\ %{}) do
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
            trigger_message: "old request",
            input: %{}
          },
          run_attrs
        )
      )

    {conv, run}
  end

  describe "plan-first mode" do
    test "toggle flips and a plan-first send enqueues a :plan run", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert render(view) =~ "Plan first: off"
      assert render_click(view, "toggle_plan_first") =~ "Plan first: on"

      view
      |> form("form[phx-submit='send_chat']", %{message: "plan a rewrite"})
      |> render_submit()

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => ctx.page.id, "run_type" => "plan"}
      )
    end

    test "a drafted plan renders the card; approve enqueues the execute run + approves the plan",
         ctx do
      plan =
        plan_fixture(%{
          subject: %{type: :page, id: ctx.page.id, project_id: ctx.page.project_id},
          title: "Rewrite intro",
          markdown_body: "1. **Tighten the intro**"
        })

      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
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
      assert html =~ "Rewrite intro"
      assert html =~ "Tighten the intro"

      refute render_click(view, "approve_plan") =~ ~s(data-role="plan-review-card")
      assert Blackboex.Plans.get_plan!(plan.id).status == "approved"
      assert_enqueued(worker: KickoffWorker, args: %{"subject_id" => ctx.page.id})
    end

    test "discard deletes the draft and clears the card", ctx do
      plan =
        plan_fixture(%{
          subject: %{type: :page, id: ctx.page.id, project_id: ctx.page.project_id},
          title: "Throwaway"
        })

      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))

      assert render(view) =~ ~s(data-role="plan-review-card")
      refute render_click(view, "discard_plan") =~ ~s(data-role="plan-review-card")
      assert_raise Ecto.NoResultsError, fn -> Blackboex.Plans.get_plan!(plan.id) end
    end
  end

  describe "mount" do
    test "initializes chat assigns with empty defaults", ctx do
      {:ok, view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert html =~ "Page Assistant"
      # chat panel renders (open by default)
      assert has_element?(view, "#page-chat-timeline")
    end

    test "hydrates chat history from existing active conversation", ctx do
      {_conv, run} = seed_active_run(ctx.page, ctx.user)

      {:ok, _} =
        AgentConversations.append_event(run, %{event_type: :user_message, content: "old request"})

      {:ok, _view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert html =~ "old request"
    end
  end

  describe "toggle_chat" do
    test "collapses and re-opens the chat sidebar", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))

      open_chat(view)
      refute has_element?(view, "#page-chat-timeline")

      open_chat(view)
      assert has_element?(view, "#page-chat-timeline")
    end
  end

  describe "send_chat" do
    test "empty message is a no-op — nothing enqueued", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))

      view
      |> form(~s(form[phx-submit="send_chat"]), %{message: "   "})
      |> render_submit()

      refute_enqueued(worker: KickoffWorker)
    end

    test "valid message enqueues the unified KickoffWorker and appends the user message", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))

      html =
        view
        |> form(~s(form[phx-submit="send_chat"]), %{message: "write intro"})
        |> render_submit()

      assert html =~ "write intro"
      assert html =~ "Agent thinking"

      assert_enqueued(
        worker: KickoffWorker,
        args: %{
          "subject_type" => "page",
          "subject_id" => ctx.page.id,
          "trigger_message" => "write intro"
        }
      )
    end

    test "chat_input_change updates input assign", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))

      html =
        view
        |> form(~s(form[phx-submit="send_chat"]), %{message: "parcial"})
        |> render_change()

      assert html =~ ~s(value="parcial")
    end
  end

  describe "PubSub flow" do
    test ":agent_run_started triggers thinking state", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()

      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      assert render(view) =~ "Agent thinking"
    end

    test "a screen that opened before the run shows what was asked when it starts", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      {_conv, run} = seed_active_run(ctx.page, ctx.user)

      {:ok, _} =
        AgentConversations.append_event(run, %{event_type: :user_message, content: "a guide"})

      refute render(view) =~ "a guide"
      send(view.pid, {:agent_run_started, %{run_id: run.id, run_type: :generate}})
      assert render(view) =~ "a guide"
    end

    test ":agent_delta accumulates into the streaming block", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()

      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})
      send(view.pid, {:agent_delta, %{kind: :content, delta: "# AI Title", run_id: run_id}})

      html = render(view)
      assert html =~ "AI Title"
    end

    test ":agent_run_completed reloads page, appends assistant message, updates content", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      # Persist the edit before broadcasting (matches the ChainRunner order).
      {:ok, _} =
        Pages.record_ai_edit(ctx.page, "# AI-generated body", %{organization: ctx.org})

      send(
        view.pid,
        {:agent_run_completed,
         %{run_id: run_id, result: %{content: "# AI-generated body", summary: "wrote body"}}}
      )

      html = render(view)
      assert html =~ "wrote body"
      refute html =~ "Agent thinking"

      reloaded = Pages.get_page(ctx.project.id, ctx.page.id)
      assert reloaded.content == "# AI-generated body"
    end

    test ":agent_run_failed says why, in the chat and in a message", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()

      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      send(
        view.pid,
        {:agent_run_failed, %{reason: "The provider is not available", run_id: run_id}}
      )

      html = render(view)
      assert html =~ "Agent failed: The provider is not available"
    end

    test ":chat_slow_warning adds a warning message when still loading", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      send(view.pid, :chat_slow_warning)

      assert render(view) =~ "The agent is still working"
    end

    test "deltas from a different run_id are ignored", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      send(view.pid, {:agent_run_started, %{run_id: "a", run_type: :edit}})
      send(view.pid, {:agent_delta, %{kind: :content, delta: "NOISE", run_id: "other"}})

      refute render(view) =~ "NOISE"
    end

    test "cancel_chat cancels the active durable run and shows a stable message", ctx do
      {_conv, run} = seed_active_run(ctx.page, ctx.user)
      {:ok, _} = AgentConversations.mark_run_running(run)

      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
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
      {:ok, _view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert html =~ "Agent run canceled."
    end
  end

  describe "what the agent gives back" do
    test "the answer to a question stays in the chat, and there is nothing to review", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      send(view.pid, {:agent_run_started, %{run_id: "a", run_type: :edit}})
      send(view.pid, {:agent_delta, %{kind: :explain, delta: "It is **ne", run_id: "a"}})
      assert render(view) =~ "It is"

      result = %{kind: :explain, summary: "It is **near** the sea."}
      send(view.pid, {:agent_run_completed, %{run_id: "a", result: result}})

      html = render(view)
      assert html =~ "<strong>near</strong>"
      refute html =~ "Agent thinking"
      refute has_element?(view, ~s([data-role="artifact-review-bar"]))
    end

    test "the review shows the lines that change, or the whole page", ctx do
      {:ok, _page} = Pages.update_page(ctx.page, %{content: "# Trip\n\nFish."})
      {view, html} = proposal(ctx, "# Trip\n\nMeat.")

      assert html =~ "Fish."
      assert has_element?(view, ~s(#page-changes [data-change="ins"]), "Meat.")
      assert has_element?(view, ~s(#page-changes [data-change="del"]), "Fish.")
      refute has_element?(view, "#page-tiptap-editor")

      view |> element(~s(button[phx-click="toggle_changes"])) |> render_click()
      assert has_element?(view, "#page-tiptap-editor")
      refute has_element?(view, "#page-changes")

      html = view |> element(~s(button[phx-click="accept_proposal"])) |> render_click()
      assert html =~ "The change was accepted."
      assert Pages.get_page(ctx.project.id, ctx.page.id).content == "# Trip\n\nMeat."

      {:ok, _view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert html =~ "The change was accepted."
    end

    test "a page that was empty has nothing to compare", ctx do
      {:ok, _page} = Pages.update_page(ctx.page, %{content: ""})
      {view, _html} = proposal(ctx, "# New")
      assert has_element?(view, ~s([data-role="artifact-review-bar"]))
      refute has_element?(view, "#page-changes")
      refute has_element?(view, ~s(button[phx-click="toggle_changes"]))

      html = view |> element(~s(button[phx-click="reject_proposal"])) |> render_click()
      assert html =~ "The change was rejected."
    end
  end

  # Opens the page after a run that ended with a proposal
  defp proposal(ctx, content) do
    {_conv, run} = seed_active_run(ctx.page, ctx.user)
    page = Pages.get_page(ctx.project.id, ctx.page.id)

    {:ok, _} =
      Blackboex.ArtifactProposals.propose_for_run(page, run, %{"content" => content})

    {:ok, _} = AgentConversations.complete_run(run, %{})
    {:ok, view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
    {view, html}
  end

  describe "new_chat" do
    test "archives active conversation and clears chat_messages", ctx do
      {conv, run} = seed_active_run(ctx.page, ctx.user)

      {:ok, _} =
        AgentConversations.append_event(run, %{event_type: :user_message, content: "old request"})

      {:ok, _} = AgentConversations.complete_run(run, %{})

      {:ok, view, html} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      assert html =~ "old request"

      html =
        view
        |> element(~s(button[phx-click="new_chat"]))
        |> render_click()

      refute html =~ "old request"

      assert AgentConversations.get_conversation(conv.id).status == :archived

      active = AgentConversations.get_active_conversation(page_subject(ctx.page))
      assert active && active.id != conv.id
    end

    test "is blocked while chat is loading", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      html = render(view)
      # New conversation button is disabled during loading
      assert html =~ "disabled"
      assert html =~ ~s(phx-click="new_chat")
    end
  end

  describe "error UX" do
    test "an answer that the model starts again clears what was on the screen", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      send(view.pid, {:agent_run_started, %{run_id: "a", run_type: :edit}})
      send(view.pid, {:agent_delta, %{kind: :content, delta: "FIRSTTRY", run_id: "a"}})
      assert render(view) =~ "FIRSTTRY"

      send(view.pid, {:agent_stream_reset, %{run_id: "a"}})
      refute render(view) =~ "FIRSTTRY"
    end

    test "slow_warning is suppressed after run_completed arrived first", ctx do
      {:ok, view, _} = live(ctx.conn, edit_path(ctx.org, ctx.project, ctx.page))
      run_id = Ecto.UUID.generate()

      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :edit}})

      {:ok, _} = Pages.record_ai_edit(ctx.page, "x", %{organization: ctx.org})

      send(
        view.pid,
        {:agent_run_completed, %{run_id: run_id, result: %{content: "x", summary: "ok"}}}
      )

      send(view.pid, :chat_slow_warning)

      refute render(view) =~ "The agent is still working"
    end
  end

  # Cross-org IDOR for the chat path is exercised at the agent layer
  # (Blackboex.PageAgentIntegrationTest "rejects pages outside the scope org")
  # and at the router level by SetOrganizationFromUrl.
end

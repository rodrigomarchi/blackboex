defmodule BlackboexWeb.ApiLive.Edit.ChatLiveTest do
  use BlackboexWeb.ConnCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  @moduletag :liveview

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Apis
  alias Blackboex.ArtifactProposals
  alias Blackboex.Plans

  setup [:register_and_log_in_user, :create_org_and_api]

  setup %{api: api, user: user} do
    api_file_fixture(%{
      api: api,
      path: "/src/handler.ex",
      content: "def handle(_), do: %{version: 1}",
      file_type: "source",
      created_by_id: user.id
    })

    :ok
  end

  describe "project-scoped routing" do
    test "agent_run_started keeps the project-scoped chat route", %{
      conn: conn,
      org: org,
      project: project,
      api: api,
      user: user
    } do
      path = project_chat_path(org, project, api)
      {:ok, lv, _html} = live(conn, path)

      run = running_agent_run(api, user)
      send(lv.pid, {:agent_run_started, %{run_id: run.id, run_type: :edit}})

      assert_patch(lv, path)
      assert is_binary(render(lv))
    end
  end

  describe "the conversation" do
    setup %{api: api, user: user} do
      for text <- ["First request", "Second request"] do
        run = running_agent_run(api, user)
        event = %{event_type: :user_message, content: text}
        {:ok, _event} = AgentConversations.append_event(run, event)
        {:ok, _run} = AgentConversations.complete_run(run, %{run_summary: "ok"})
      end

      :ok
    end

    test "has all its requests after a reload", %{conn: conn, api: api} do
      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      assert html =~ "First request"
      assert html =~ "Second request"
    end

    test "a new one starts empty, also for the AI", %{conn: conn, api: api} do
      {:ok, lv, _html} = live(conn, api_editor(api, "chat"))
      refute render_click(lv, "clear_conversation") =~ "Second request"

      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      refute html =~ "Second request"
      assert AgentConversations.thread_history(%{type: :api, id: api.id}) == []
    end
  end

  describe "durable artifact proposals" do
    test "reloads a pending proposal after an unaccepted completed run", %{
      conn: conn,
      api: api,
      user: user
    } do
      _proposal =
        api_artifact_proposal_fixture(api, %{
          user_id: user.id,
          summary: "Pending durable change",
          files: [
            %{
              path: "/src/handler.ex",
              content: "def handle(_), do: %{version: 2}",
              file_type: "source"
            }
          ]
        })

      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))

      assert html =~ "API proposal ready"
      assert html =~ "Pending durable change"
      assert html =~ "Accept"
      assert html =~ "Reject"

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"
    end

    test "shows what changes in each file, and the files that are new", ctx do
      proposal =
        api_artifact_proposal_fixture(ctx.api, %{
          user_id: ctx.user.id,
          summary: "Two changes\n- and a detail",
          files: [
            %{path: "/src/handler.ex", content: "def handle(_), do: %{version: 2}"},
            %{path: "/src/prices.ex", content: "defmodule Prices do\nend"}
          ]
        })

      {:ok, _run} =
        proposal.run_id
        |> AgentConversations.get_run!()
        |> AgentConversations.complete_run(%{run_summary: "ok"})

      {:ok, lv, _html} = live(ctx.conn, api_editor(ctx.api, "chat"))

      assert has_element?(lv, "[data-change=del]", "version: 1")
      assert has_element?(lv, "[data-change=ins]", "version: 2")
      refute lv |> element("[data-role=artifact-review-bar]") |> render() =~ "detail"

      lv |> element("button[phx-click=toggle_changes]") |> render_click()
      refute has_element?(lv, "[data-change]")

      lv |> element("[role=treeitem][phx-value-path='/src/prices.ex']") |> render_click()
      refute has_element?(lv, "button[phx-click=toggle_changes]")
      assert render(lv) =~ "Prices"

      html = render_click(lv, "reject_proposal")
      assert html =~ "The change was rejected."
      refute has_element?(lv, "[phx-value-path='/src/prices.ex']")
      assert has_element?(lv, "button[phx-click=save_code]")
    end

    test "reject marks the durable proposal rejected without changing files or versions", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      proposal =
        api_artifact_proposal_fixture(api, %{
          user_id: user.id,
          summary: "Reject this change",
          files: [
            %{
              path: "/src/handler.ex",
              content: "def handle(_), do: %{version: 2}",
              file_type: "source"
            }
          ]
        })

      {:ok, lv, _html} = live(conn, api_editor(api, "chat"))

      render_click(lv, "reject_proposal")

      assert ArtifactProposals.get_proposal(org.id, proposal.id).status == "rejected"

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"

      assert Apis.list_versions(api.id) == []

      html = render(lv)
      refute html =~ "Accept"
      refute html =~ "Reject"
      assert html =~ "Proposal rejected"
    end

    test "accept applies the proposed files exactly once", %{
      conn: conn,
      api: api,
      user: user
    } do
      _proposal =
        api_artifact_proposal_fixture(api, %{
          user_id: user.id,
          summary: "Accept this change",
          files: [
            %{
              path: "/src/handler.ex",
              content: "def handle(_), do: %{version: 2}",
              file_type: "source"
            }
          ],
          validation_metadata: %{"compilation" => "pass"}
        })

      {:ok, lv, _html} = live(conn, api_editor(api, "chat"))

      render_click(lv, "accept_proposal")
      render_click(lv, "accept_proposal")

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 2}"

      assert [%{source: "chat_edit"}] = Apis.list_versions(api.id)

      html = render(lv)
      refute html =~ "Accept"
      refute html =~ "Reject"
      assert html =~ "Proposal applied"
    end
  end

  describe "streaming placeholders" do
    test "file_started selects a virtual streaming file without creating an ApiFile", %{
      conn: conn,
      api: api,
      user: user
    } do
      {:ok, lv, _html} = live(conn, api_editor(api, "chat"))
      run = start_agent_run(lv, api, user)

      send(lv.pid, {:file_started, %{run_id: run.id, path: "/src/streamed_helper.ex"}})

      assert render(lv) =~ "/src/streamed_helper.ex"
      assert Apis.get_file(api.id, "/src/streamed_helper.ex") == nil
    end

    test "a run that stops leaves no file and no step that seems to work", %{
      conn: conn,
      api: api,
      user: user
    } do
      for stop <- [
            fn lv, _run -> render_click(lv, "cancel_pipeline") end,
            fn lv, run -> send(lv.pid, {:agent_run_failed, %{run_id: run.id, reason: "No"}}) end
          ] do
        {:ok, lv, _html} = live(conn, api_editor(api, "chat"))
        run = start_agent_run(lv, api, user)
        send(lv.pid, {:agent_action, %{run_id: run.id, tool: "generate_code", args: %{}}})
        send(lv.pid, {:file_started, %{run_id: run.id, path: "/src/unwritten.ex"}})
        html = render(lv)
        assert html =~ "unwritten.ex"
        assert html =~ "Thinking..."

        stop.(lv, run)
        html = render(lv)
        refute html =~ "unwritten.ex"
        refute html =~ "Thinking..."
        assert html =~ "stopped"
        AgentConversations.fail_run(run, "No")
      end
    end

    test "an API whose run was cancelled is free, also after a reload", ctx do
      %{conn: conn, api: api, user: user} = ctx
      {:ok, _api} = Apis.update_api(api, %{generation_status: "generating"})
      running_agent_run(api, user)
      {:ok, lv, html} = live(conn, api_editor(api, "chat"))
      assert html =~ "AI is working"

      refute render_click(lv, "cancel_pipeline") =~ "AI is working"
      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      refute html =~ "AI is working"
    end

    test "late file events after cancel are ignored", %{
      conn: conn,
      api: api,
      user: user
    } do
      {:ok, lv, _html} = live(conn, api_editor(api, "chat"))
      run = start_agent_run(lv, api, user)

      render_click(lv, "cancel_pipeline")
      assert AgentConversations.get_run!(run.id).status == :cancelled

      send(lv.pid, {:file_started, %{run_id: run.id, path: "/src/stale_stream.ex"}})
      send(lv.pid, {:file_completed, %{run_id: run.id, path: "/src/stale_done.ex"}})

      html = render(lv)
      refute html =~ "/src/stale_stream.ex"
      refute html =~ "/src/stale_done.ex"
      assert html =~ "Agent run canceled."

      # Also after the page is opened again
      {:ok, _lv, html} = live(conn, api_editor(api, "chat"))
      assert html =~ "Agent run canceled."
    end
  end

  describe "plan-first mode" do
    defp chat_path(api), do: api_editor(api, "chat")

    test "toggling plan-first flips the composer toggle", %{conn: conn, api: api} do
      {:ok, lv, html} = live(conn, chat_path(api))
      assert html =~ "Plan first: off"
      assert render_click(lv, "toggle_plan_first") =~ "Plan first: on"
    end

    test "a plan-first send enqueues a :plan run", %{conn: conn, api: api} do
      {:ok, lv, _} = live(conn, chat_path(api))
      render_click(lv, "toggle_plan_first")

      lv
      |> form("form[phx-submit='send_chat']", %{chat_input: "plan an edit"})
      |> render_submit()

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => api.id, "run_type" => "plan"}
      )
    end

    test "a drafted plan renders the review card and approving enqueues the execute run",
         %{conn: conn, api: api, user: user} do
      plan =
        plan_fixture(%{
          subject: %{type: :api, id: api.id, project_id: api.project_id},
          title: "Add validation",
          markdown_body: "1. **Validate body**"
        })

      {:ok, lv, _} = live(conn, chat_path(api))
      run = start_agent_run(lv, api, user)
      {:ok, _} = Blackboex.AgentConversations.complete_run(run, %{})

      send(
        lv.pid,
        {:agent_run_completed,
         %{
           run_id: run.id,
           result: %{kind: :plan, plan_id: plan.id}
         }}
      )

      html = render(lv)
      assert html =~ ~s(data-role="plan-review-card")
      assert html =~ "Add validation"
      assert html =~ "Validate body"

      html = render_click(lv, "approve_plan")
      refute html =~ ~s(data-role="plan-review-card")
      assert html =~ "Build this plan:"

      assert Plans.get_plan!(plan.id).status == "approved"
      assert_enqueued(worker: KickoffWorker, args: %{"subject_id" => api.id})
    end

    test "discarding a drafted plan clears the card and deletes the draft row",
         %{conn: conn, api: api} do
      plan =
        plan_fixture(%{
          subject: %{type: :api, id: api.id, project_id: api.project_id},
          title: "Throwaway"
        })

      {:ok, lv, _} = live(conn, chat_path(api))

      assert render(lv) =~ ~s(data-role="plan-review-card")

      html = render_click(lv, "discard_plan")
      refute html =~ ~s(data-role="plan-review-card")
      assert html =~ "The plan was discarded."
      assert_raise Ecto.NoResultsError, fn -> Plans.get_plan!(plan.id) end
    end
  end

  defp project_chat_path(org, project, api) do
    ~p"/orgs/#{org.slug}/projects/#{project.slug}/apis/#{api.slug}/edit/chat"
  end

  defp start_agent_run(lv, api, user) do
    run = running_agent_run(api, user)

    send(lv.pid, {:agent_run_started, %{run_id: run.id, run_type: :edit}})
    render(lv)
    run
  end

  defp running_agent_run(api, user) do
    {:ok, conversation} =
      AgentConversations.get_or_create_active_conversation(%{
        type: :api,
        id: api.id,
        organization_id: api.organization_id,
        project_id: api.project_id
      })

    {:ok, run} =
      AgentConversations.create_run(%{
        conversation_id: conversation.id,
        subject_type: :api,
        subject_id: api.id,
        user_id: user.id,
        organization_id: api.organization_id,
        project_id: api.project_id,
        run_type: :edit,
        trigger_message: "edit"
      })

    {:ok, run} = AgentConversations.mark_run_running(run)
    run
  end
end

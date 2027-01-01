defmodule BlackboexWeb.FlowLive.ChatTest do
  use BlackboexWeb.ConnCase, async: false
  use Oban.Testing, repo: Blackboex.Repo

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.KickoffWorker
  alias Blackboex.Agents.Topics

  @moduletag :liveview
  # Several tests simulate FlowAgent run lifecycle (success/failure broadcasts)
  # which causes the LiveView to log warnings; capture them.
  @moduletag :capture_log

  setup :register_and_log_in_user

  defp do_setup_flow(user) do
    [org | _] = Blackboex.Organizations.list_user_organizations(user)

    {:ok, flow} =
      Blackboex.Flows.create_flow(%{
        name: "Chat Flow",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id
      })

    %{org: org, flow: flow}
  end

  defp flow_subject(flow) do
    %{
      type: :flow,
      id: flow.id,
      organization_id: flow.organization_id,
      project_id: flow.project_id
    }
  end

  defp seed_active_run(flow, user, run_attrs) do
    {:ok, conv} = AgentConversations.get_or_create_active_conversation(flow_subject(flow))

    {:ok, run} =
      AgentConversations.create_run(
        Map.merge(
          %{
            conversation_id: conv.id,
            subject_type: :flow,
            subject_id: flow.id,
            organization_id: flow.organization_id,
            project_id: flow.project_id,
            user_id: user.id,
            run_type: :edit,
            trigger_message: "seeded",
            input: %{}
          },
          run_attrs
        )
      )

    {conv, run}
  end

  describe "plan-first mode" do
    defp open_flow_chat(conn, flow) do
      {:ok, view, _} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()
      view
    end

    test "toggle flips and a plan-first send enqueues a :plan run", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      view = open_flow_chat(conn, flow)

      assert render(view) =~ "Plan first: off"
      assert render_click(view, "toggle_plan_first") =~ "Plan first: on"

      view
      |> form("form[phx-submit='send_chat']", %{message: "plan an http step"})
      |> render_submit()

      assert_enqueued(
        worker: KickoffWorker,
        args: %{"subject_id" => flow.id, "run_type" => "plan"}
      )
    end

    test "a drafted plan renders the card; approve enqueues the execute run + approves the plan",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)

      plan =
        plan_fixture(%{
          subject: %{type: :flow, id: flow.id, project_id: flow.project_id},
          title: "Add HTTP step",
          markdown_body: "1. **Insert http_request node**"
        })

      view = open_flow_chat(conn, flow)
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
      assert html =~ "Add HTTP step"
      assert html =~ "Insert http_request node"

      refute render_click(view, "approve_plan") =~ ~s(data-role="plan-review-card")
      assert Blackboex.Plans.get_plan!(plan.id).status == "approved"
      assert_enqueued(worker: KickoffWorker, args: %{"subject_id" => flow.id})
    end

    test "the person changes the plan, and the build follows their text", %{
      conn: conn,
      user: user
    } do
      %{flow: flow} = do_setup_flow(user)
      subject = %{type: :flow, id: flow.id, project_id: flow.project_id}
      plan = plan_fixture(%{subject: subject, markdown_body: "1. **Up to 1000**"})
      view = open_flow_chat(conn, flow)

      view |> element(~s(button[phx-click="edit_plan"])) |> render_click()
      view |> form("#plan-form", %{plan: "1. **Up to 500**"}) |> render_change()
      html = view |> element(~s(button[phx-click="edit_plan"])) |> render_click()
      assert html =~ "<strong>Up to 500</strong>"

      html = view |> element(~s(button[phx-click="approve_plan"])) |> render_click()
      refute html =~ ~s(data-role="plan-review-card")
      assert html =~ "Build this plan:"
      assert html =~ "<strong>Up to 500</strong>"

      assert %{status: "approved", markdown_body: "1. **Up to 500**"} =
               Blackboex.Plans.get_plan!(plan.id)
    end

    test "a plan that another tab replaced is not built", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      subject = %{type: :flow, id: flow.id, project_id: flow.project_id}
      plan = plan_fixture(%{subject: subject, title: "The old one"})
      view = open_flow_chat(conn, flow)

      Blackboex.Plans.discard_plan(plan.id)
      plan_fixture(%{subject: subject, title: "The new one"})

      html = view |> element(~s(button[phx-click="approve_plan"])) |> render_click()
      assert html =~ "not the last one"
      assert html =~ "The new one"
      refute_enqueued(worker: KickoffWorker)
    end

    test "discard deletes the draft and clears the card", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)

      plan =
        plan_fixture(%{
          subject: %{type: :flow, id: flow.id, project_id: flow.project_id},
          title: "Throwaway"
        })

      view = open_flow_chat(conn, flow)

      assert render(view) =~ ~s(data-role="plan-review-card")
      refute render_click(view, "discard_plan") =~ ~s(data-role="plan-review-card")
      assert_raise Ecto.NoResultsError, fn -> Blackboex.Plans.get_plan!(plan.id) end
    end
  end

  describe "mount" do
    test "chat is closed by default", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      refute has_element?(view, "#flow-chat-timeline")
    end

    test "'Agent' button is visible in header", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, _view, html} = live(conn, flow_editor(flow))

      assert html =~ "Agent"
    end
  end

  describe "toggle_chat" do
    test "clicking 'Agent' button opens the chat drawer", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      view |> element("button", "Agent") |> render_click()

      assert has_element?(view, "#flow-chat-timeline")
    end

    test "clicking 'Agent' twice closes the chat drawer", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      view |> element("button", "Agent") |> render_click()
      assert has_element?(view, "#flow-chat-timeline")

      view |> element("button", "Agent") |> render_click()
      refute has_element?(view, "#flow-chat-timeline")
    end
  end

  describe "send_chat" do
    test "empty message is a noop (no Oban job enqueued)", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()

      view
      |> form("form[phx-submit='send_chat']", %{"message" => "   "})
      |> render_submit()

      refute_enqueued(worker: KickoffWorker)
    end

    test "valid message enqueues the unified KickoffWorker and shows loading",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()

      html =
        view
        |> form("form[phx-submit='send_chat']", %{"message" => "create a hello world flow"})
        |> render_submit()

      # user message shown in the timeline
      assert html =~ "create a hello world flow"

      assert_enqueued(
        worker: KickoffWorker,
        args: %{
          "subject_type" => "flow",
          "subject_id" => flow.id,
          "trigger_message" => "create a hello world flow"
        }
      )
    end

    test "second concurrent message shows busy error", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()

      scope = %{user: %{id: user.id}, organization: %{id: flow.organization_id}}
      assert {:ok, %Oban.Job{}} = Blackboex.FlowAgent.start(flow, scope, "already running")

      html =
        view
        |> form("form[phx-submit='send_chat']", %{"message" => "new request"})
        |> render_submit()

      assert html =~ "A request is already in progress"
    end
  end

  describe "handle_info broadcasts" do
    test "{:agent_run_started} sets chat_loading",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :generate}}
      )

      :timer.sleep(50)
      html = render(view)
      assert html =~ "Agent thinking"
    end

    test "{:agent_delta, kind: :explain} streams markdown into the panel",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :edit}}
      )

      :timer.sleep(50)

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_delta,
         %{kind: :explain, delta: "This flow **validates** events.", run_id: run_id}}
      )

      :timer.sleep(50)
      html = render(view)

      # Markdown is rendered — the bold tag must appear.
      assert html =~ "<strong>validates</strong>"
    end

    test "the chat says what the agent does while it checks the flow", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))
      run_id = Ecto.UUID.generate()
      send(view.pid, {:agent_run_started, %{run_id: run_id, run_type: :generate}})
      send(view.pid, {:agent_delta, %{kind: :definition, delta: "the flow", run_id: run_id}})

      send(
        view.pid,
        {:agent_stream_reset, %{run_id: run_id, doing: "Running the flow with the examples..."}}
      )

      html = render(view)
      assert html =~ "Running the flow with the examples..."
      refute html =~ "the flow</"

      # The next run starts from the beginning
      send(view.pid, {:agent_run_started, %{run_id: Ecto.UUID.generate(), run_type: :edit}})
      assert render(view) =~ "Agent thinking..."
    end

    test "{:agent_delta, kind: :definition} appends to the stream view",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :generate}}
      )

      :timer.sleep(50)

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_delta, %{kind: :definition, delta: "{\"version\":\"1.0\"", run_id: run_id}}
      )

      :timer.sleep(50)
      html = render(view)
      assert html =~ "version"
    end

    test "{:agent_run_completed, kind: :explain} appends assistant message, NO canvas reload",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()

      # Simulate a user having sent a message that's currently loading.
      view
      |> form("form[phx-submit='send_chat']", %{"message" => "explain the flow"})
      |> render_submit()

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :edit}}
      )

      :timer.sleep(50)

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_completed,
         %{run_id: run_id, result: %{kind: :explain, answer: "This flow validates the event."}}}
      )

      :timer.sleep(80)
      html = render(view)

      assert html =~ "This flow validates the event"
      refute html =~ "Agent thinking"
    end

    test "{:agent_run_completed, kind: :edit} updates flow and pushes reload",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :generate}}
      )

      :timer.sleep(50)

      new_definition = linear_definition()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_completed,
         %{
           run_id: run_id,
           result: %{kind: :edit, definition: new_definition, summary: "criei o hello"}
         }}
      )

      :timer.sleep(80)
      html = render(view)

      assert html =~ "criei o hello"
      refute html =~ "Agent thinking"
    end

    test "{:agent_run_failed} shows system message", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      run_id = Ecto.UUID.generate()

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_started, %{run_id: run_id, run_type: :generate}}
      )

      :timer.sleep(50)

      Phoenix.PubSub.broadcast(
        Blackboex.PubSub,
        Topics.subject_topic(:flow, flow.id),
        {:agent_run_failed, %{run_id: run_id, reason: "boom"}}
      )

      :timer.sleep(50)
      html = render(view)
      assert html =~ "boom"
    end

    test "cancel_chat cancels the active durable run and shows a stable message",
         %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {_conv, run} = seed_active_run(flow, user, %{trigger_message: "cancel me"})
      {:ok, _} = AgentConversations.mark_run_running(run)

      {:ok, view, _html} = live(conn, flow_editor(flow))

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
      assert render(open_flow_chat(conn, flow)) =~ "Agent run canceled."
    end
  end

  describe "llm_not_configured banner" do
    test "shows banner in drawer when project has no LLM provider", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {:ok, view, _html} = live(conn, flow_editor(flow))

      view |> element("button", "Agent") |> render_click()

      assert_has(view, ~s([data-role="llm-not-configured-banner"]))
    end

    test "hides banner when project has an LLM provider", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)

      llm_integration_fixture(%{
        project: Blackboex.Repo.get!(Blackboex.Projects.Project, flow.project_id)
      })

      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()

      refute_has(view, ~s([data-role="llm-not-configured-banner"]))
    end
  end

  describe "new_chat" do
    test "archives current conversation and clears messages", %{conn: conn, user: user} do
      %{flow: flow} = do_setup_flow(user)
      {_conv, run} = seed_active_run(flow, user, %{run_type: :edit, trigger_message: "oi"})
      {:ok, _} = AgentConversations.append_event(run, %{event_type: :user_message, content: "oi"})
      {:ok, _} = AgentConversations.complete_run(run, %{})

      {:ok, view, _html} = live(conn, flow_editor(flow))
      view |> element("button", "Agent") |> render_click()
      assert render(view) =~ "oi"

      # Clicking "New conversation" archives the current thread.
      view |> element("button", "New conversation") |> render_click()

      # Old active conversation is archived (no active conversation remains).
      refute AgentConversations.get_active_conversation(flow_subject(flow))
    end
  end
end

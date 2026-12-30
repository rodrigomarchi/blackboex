defmodule BlackboexWeb.Helpers.AgentChatTest do
  @moduledoc "The four chats follow their agent in the same way, so they have the same tests."

  use BlackboexWeb.ConnCase, async: false

  alias Blackboex.AgentConversations
  alias Blackboex.Agents.Topics

  @moduletag :liveview
  @moduletag :capture_log

  @cancel ~s(button[phx-click="cancel_chat"], button[phx-click="cancel_pipeline"])

  setup [:register_and_log_in_user, :create_org_and_api]

  setup %{user: user, org: org, project: project, api: api} do
    attrs = %{user: user, org: org, project: project}
    base = "/orgs/#{org.slug}/projects/#{project.slug}"
    flow = flow_fixture(attrs)
    page = page_fixture(attrs)
    playground = playground_fixture(attrs)

    %{
      subjects: %{
        api: {api, "/apis/#{api.id}/edit/chat?org=#{org.id}"},
        flow: {flow, "#{base}/flows/#{flow.id}/edit"},
        page: {page, "#{base}/pages/#{page.slug}/edit"},
        playground: {playground, "#{base}/playgrounds/#{playground.slug}/edit"}
      }
    }
  end

  for type <- [:api, :flow, :page, :playground] do
    describe "#{type} chat" do
      @describetag type: type

      test "a run that ends at once does not leave the chat waiting", ctx do
        {_entity, path} = subject = Map.fetch!(ctx.subjects, ctx.type)
        {:ok, view, _html} = live(ctx.conn, path)

        run = create_run(ctx, subject)
        started = Map.take(run, [:subject_type, :subject_id, :run_type])
        Topics.broadcast(run, {:agent_run_started, Map.put(started, :run_id, run.id)})
        fail_run(run)

        refute has_element?(view, @cancel)
        assert render(view) =~ "Agent failed"
      end

      test "a screen that opens during a run follows it to the end", ctx do
        {_entity, path} = subject = Map.fetch!(ctx.subjects, ctx.type)
        run = create_run(ctx, subject)

        {:ok, view, _html} = live(ctx.conn, path)
        assert_has(view, @cancel)

        fail_run(run)
        refute_has(view, @cancel)
        assert render(view) =~ "Agent failed"
      end

      test "ignores the end of a run that it does not follow", ctx do
        {_entity, path} = subject = Map.fetch!(ctx.subjects, ctx.type)
        run = create_run(ctx, subject)
        {:ok, view, _html} = live(ctx.conn, path)

        Topics.broadcast(
          run,
          {:agent_run_failed, %{run_id: Ecto.UUID.generate(), reason: "old"}}
        )

        assert_has(view, @cancel)
        refute render(view) =~ "Agent failed"
      end
    end
  end

  defp create_run(ctx, {entity, _path}) do
    agent_run_fixture(%{:subject_type => ctx.type, ctx.type => entity, :user => ctx.user})
  end

  defp fail_run(run) do
    {:ok, _run} = AgentConversations.fail_run(run, "boom")
    Topics.broadcast(run, {:agent_run_failed, %{run_id: run.id, reason: "boom"}})
  end
end

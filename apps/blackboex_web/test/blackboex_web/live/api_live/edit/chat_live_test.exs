defmodule BlackboexWeb.ApiLive.Edit.ChatLiveTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

  alias Blackboex.AgentConversations
  alias Blackboex.Apis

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

  describe "durable edit proposals" do
    test "reloads a pending proposal after an unaccepted completed run", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      _proposal =
        api_edit_proposal_fixture(api, %{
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

      {:ok, _lv, html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")

      assert html =~ "Proposed Change"
      assert html =~ "Pending durable change"
      assert html =~ "Accept"
      assert html =~ "Reject"

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"
    end

    test "reject marks the durable proposal rejected without changing files or versions", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      proposal =
        api_edit_proposal_fixture(api, %{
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

      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")

      render_click(lv, "reject_edit")

      assert Apis.get_edit_proposal(org.id, proposal.id).status == "rejected"

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 1}"

      assert Apis.list_versions(api.id) == []

      html = render(lv)
      refute html =~ "Accept"
      refute html =~ "Reject"
      assert html =~ "Change rejected"
    end

    test "accept applies the proposed files exactly once", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      _proposal =
        api_edit_proposal_fixture(api, %{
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

      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")

      render_click(lv, "accept_edit")
      render_click(lv, "accept_edit")

      assert Apis.get_file(api.id, "/src/handler.ex").content ==
               "def handle(_), do: %{version: 2}"

      assert [%{source: "chat_edit"}] = Apis.list_versions(api.id)

      html = render(lv)
      refute html =~ "Accept"
      refute html =~ "Reject"
      assert html =~ "Change applied"
    end
  end

  describe "streaming placeholders" do
    test "manifest_ready shows virtual planned files without creating ApiFiles", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")
      run = start_agent_run(lv, api, user)

      manifest = [
        %{"path" => "/src/planned_helper.ex", "purpose" => "helper"},
        %{"path" => "/test/planned_helper_test.ex", "purpose" => "tests"}
      ]

      send(lv.pid, {:manifest_ready, %{run_id: run.id, manifest: manifest}})

      html = render(lv)
      assert html =~ "/src/planned_helper.ex"
      assert html =~ "/test/planned_helper_test.ex"
      assert Apis.get_file(api.id, "/src/planned_helper.ex") == nil
      assert Apis.get_file(api.id, "/test/planned_helper_test.ex") == nil
    end

    test "file_started selects a virtual streaming file without creating an ApiFile", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")
      run = start_agent_run(lv, api, user)

      send(lv.pid, {:file_started, %{run_id: run.id, path: "/src/streamed_helper.ex"}})

      assert render(lv) =~ "/src/streamed_helper.ex"
      assert Apis.get_file(api.id, "/src/streamed_helper.ex") == nil
    end

    test "late manifest and file events after cancel are ignored", %{
      conn: conn,
      org: org,
      api: api,
      user: user
    } do
      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")
      run = start_agent_run(lv, api, user)

      render_click(lv, "cancel_pipeline")
      assert AgentConversations.get_run!(run.id).status == :cancelled

      send(
        lv.pid,
        {:manifest_ready,
         %{
           run_id: run.id,
           manifest: [%{"path" => "/src/stale_manifest.ex", "purpose" => "late"}]
         }}
      )

      send(lv.pid, {:file_started, %{run_id: run.id, path: "/src/stale_stream.ex"}})
      send(lv.pid, {:file_completed, %{run_id: run.id, path: "/src/stale_done.ex"}})

      html = render(lv)
      refute html =~ "/src/stale_manifest.ex"
      refute html =~ "/src/stale_stream.ex"
      refute html =~ "/src/stale_done.ex"
    end
  end

  defp start_agent_run(lv, api, user) do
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

    send(lv.pid, {:agent_run_started, %{run_id: run.id, run_type: :edit}})
    render(lv)
    run
  end
end

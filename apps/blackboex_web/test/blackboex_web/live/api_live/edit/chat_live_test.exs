defmodule BlackboexWeb.ApiLive.Edit.ChatLiveTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :liveview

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
      api: api
    } do
      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")

      manifest = [
        %{"path" => "/src/planned_helper.ex", "purpose" => "helper"},
        %{"path" => "/test/planned_helper_test.ex", "purpose" => "tests"}
      ]

      send(lv.pid, {:manifest_ready, %{manifest: manifest}})

      html = render(lv)
      assert html =~ "/src/planned_helper.ex"
      assert html =~ "/test/planned_helper_test.ex"
      assert Apis.get_file(api.id, "/src/planned_helper.ex") == nil
      assert Apis.get_file(api.id, "/test/planned_helper_test.ex") == nil
    end

    test "file_started selects a virtual streaming file without creating an ApiFile", %{
      conn: conn,
      org: org,
      api: api
    } do
      {:ok, lv, _html} = live(conn, ~p"/apis/#{api.id}/edit/chat?org=#{org.id}")

      send(lv.pid, {:file_started, %{path: "/src/streamed_helper.ex"}})

      assert render(lv) =~ "/src/streamed_helper.ex"
      assert Apis.get_file(api.id, "/src/streamed_helper.ex") == nil
    end
  end
end

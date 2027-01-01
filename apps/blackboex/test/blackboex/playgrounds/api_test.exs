defmodule Blackboex.Playgrounds.ApiTest do
  use Blackboex.DataCase, async: false

  alias Blackboex.Playgrounds.Api
  alias Blackboex.Playgrounds.Http

  setup [:create_user_and_org, :create_project]

  defmodule Server do
    import Plug.Conn
    def init(pid), do: pid

    defp flow_answer, do: ~s({"output":{"ok":1},"execution_id":"1","duration_ms":2})

    def call(conn, pid) do
      {:ok, body, conn} = read_body(conn)
      send(pid, {:call, conn.request_path, get_req_header(conn, "authorization"), body})

      cond do
        body =~ "fail" -> send_resp(conn, 422, ~s({"error":"bad"}))
        body =~ "wait" -> send_resp(conn, 202, ~s({"execution_id":"1","status_url":"/1"}))
        conn.request_path =~ "webhooks" -> send_resp(conn, 200, flow_answer())
        true -> send_resp(conn, 200, ~s({"ok":1}))
      end
    end
  end

  setup %{project: project} do
    server =
      start_supervised!(
        {Bandit, plug: {Server, self()}, port: 0, ip: :loopback, startup_log: false}
      )

    {:ok, {_address, port}} = ThousandIsland.listener_info(server)
    before = Application.get_env(:blackboex, Http)
    Application.put_env(:blackboex, Http, base_url: "http://localhost:#{port}")

    on_exit(fn ->
      if before,
        do: Application.put_env(:blackboex, Http, before),
        else: Application.delete_env(:blackboex, Http)
    end)

    Process.put(:playground_project_id, project.id)
    :ok
  end

  test "a flow of the project needs only its slug", %{user: user, org: org, project: project} do
    flow = active_flow_fixture(%{user: user, org: org, project: project})

    assert {:ok, %{"ok" => 1}} = Api.call_flow(flow.slug, %{"name" => "Ana"})
    path = "/webhooks/flows/#{org.id}/#{project.id}/#{flow.slug}"
    secret = ["Bearer #{flow.webhook_secret}"]
    assert_received {:call, ^path, ^secret, ~s({"name":"Ana"})}

    assert {:ok, %{"execution_id" => "1"}} = Api.call_flow(flow.slug, %{"name" => "wait"})
  end

  test "a flow of another project does not exist here", %{user: user, org: org} do
    flow =
      active_flow_fixture(%{
        user: user,
        org: org,
        project: project_fixture(%{user: user, org: org})
      })

    assert {:error, reason} = Api.call_flow(flow.slug)
    assert reason =~ "no flow"
    refute_received {:call, _path, _secret, _body}
  end

  test "an API of the project, with a key or not", %{org: org, project: project} do
    path = "/api/#{org.slug}/#{project.slug}/prices"
    assert {:ok, %{"ok" => 1}} = Api.call_api("prices", %{"a" => 1}, "a-key")
    assert_received {:call, ^path, ["Bearer a-key"], ~s({"a":1})}

    assert {:error, "bad"} = Api.call_api("prices", %{"a" => "fail"})
    assert_received {:call, ^path, [], _body}
  end

  test "a slug cannot leave the address of the project" do
    Api.call_api("../../other/project/api", %{})
    assert_received {:call, path, _key, _body}
    refute path =~ "/../"
  end

  test "outside a project there is nothing to call" do
    Process.delete(:playground_project_id)
    assert {:error, _reason} = Api.call_flow("a")
    assert {:error, _reason} = Api.call_api("a")
  end
end

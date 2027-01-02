defmodule BlackboexWeb.FlowWebhookControllerTest do
  use BlackboexWeb.ConnCase, async: true

  describe "who can start a flow" do
    setup [:setup_org_and_flow]
    setup %{flow: flow}, do: %{flow: set_flow_active(flow, "sync")}

    defp call(flow, body, headers) do
      conn =
        for {name, value} <- [{"content-type", "application/json"} | headers],
            reduce: build_conn(),
            do: (conn -> put_req_header(conn, name, value))

      path = "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}?page=2"
      post(conn, path, body)
    end

    test "nobody without the secret, and nothing runs", %{flow: flow} do
      for headers <- [[], [{"authorization", "Bearer wrong"}]] do
        assert %{"error" => _} = flow |> call("{}", headers) |> json_response(401)
      end

      assert Blackboex.FlowExecutions.list_executions_for_flow(flow.id) == []
    end

    test "whoever signs the exact body", %{flow: flow} do
      body = ~s({"name":  "Ana"})
      mac = :crypto.mac(:hmac, :sha256, flow.webhook_secret, body)
      signature = {"x-hub-signature-256", "sha256=" <> Base.encode16(mac, case: :lower)}

      assert %{"execution_id" => _} = flow |> call(body, [signature]) |> json_response(200)
      assert flow |> call(~s({"name": "Eva"}), [signature]) |> json_response(401)
    end

    test "the flow reads the headers and the query, without the secret", %{flow: flow} do
      key = {"authorization", "Bearer #{flow.webhook_secret}"}
      conn = call(flow, "{}", [key, {"x-github-event", "push"}])
      execution = Blackboex.FlowExecutions.get_execution(json_response(conn, 200)["execution_id"])

      assert %{"headers" => headers, "query" => %{"page" => "2"}, "method" => "POST"} =
               execution.shared_state["request"]

      assert headers["x-github-event"] == "push"
      refute inspect(execution.shared_state) =~ flow.webhook_secret

      start = Enum.find(execution.node_executions, &(&1.node_type == "start"))
      assert start.output["state"]["request"]["headers"]["x-github-event"] == "push"

      {:ok, again} = Blackboex.FlowExecutor.run_again(execution)
      assert again.shared_state["request"]["headers"]["x-github-event"] == "push"
    end

    test "what cannot be saved, or is not JSON, is refused with the reason", %{flow: flow} do
      key = {"authorization", "Bearer #{flow.webhook_secret}"}
      deep = ~s({"a":) <> String.duplicate("[", 9_000) <> String.duplicate("]", 9_000) <> "}"

      assert %{"error" => error} = flow |> call(~s({"a":"x\\u0000"}), [key]) |> json_response(422)
      assert error =~ "null character"
      assert %{"error" => error} = flow |> call(deep, [key]) |> json_response(422)
      assert error =~ "levels"

      # The address is in what the flow reads too
      path = "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}"
      conn = put_req_header(build_conn(), "authorization", "Bearer #{flow.webhook_secret}")
      assert conn |> post(path <> "?a=%00") |> response(400)

      conn = put_req_header(conn, "content-type", "text/plain")

      assert %{"error" => "send the body as JSON" <> _} =
               conn |> post(path, "hi") |> json_response(415)

      assert Blackboex.FlowExecutions.list_executions_for_flow(flow.id) == []
    end

    test "a body that cannot be read has an answer in JSON", %{flow: flow} do
      key = {"authorization", "Bearer #{flow.webhook_secret}"}

      assert %{"error" => "the body is not valid" <> _} =
               flow |> call(~s({"a":), [key]) |> json_response(400)

      large = Jason.encode!(%{"name" => String.duplicate("a", 1_100_000)})

      assert %{"error" => "the body is too large: 1 MB at most"} =
               flow |> call(large, [key]) |> json_response(413)

      assert Blackboex.FlowExecutions.list_executions_for_flow(flow.id) == []
    end

    test "a list arrives in items", %{flow: flow} do
      key = {"authorization", "Bearer #{flow.webhook_secret}"}
      id = flow |> call("[1, 2]", [key]) |> json_response(200) |> Map.fetch!("execution_id")
      assert Blackboex.FlowExecutions.get_execution(id).input == %{"items" => [1, 2]}

      assert %{"error" => "send an object or a list"} =
               flow |> call("5", [key]) |> json_response(422)
    end

    test "JSON sent as a form says what to change", %{flow: flow} do
      conn =
        build_conn()
        |> put_req_header("authorization", "Bearer #{flow.webhook_secret}")
        |> put_req_header("content-type", "application/x-www-form-urlencoded")
        |> post(path(flow), ~s({"name": "Ana"}))

      assert %{"error" => "send the body as JSON" <> _} = json_response(conn, 415)
    end

    test "a GET says to send a POST", %{flow: flow} do
      for path <- [path(flow), path(flow) <> "/executions/#{Ecto.UUID.generate()}/resume/paid"] do
        conn = get(build_conn(), path)
        assert %{"error" => "this address only works with a POST" <> _} = json_response(conn, 405)
        assert get_resp_header(conn, "allow") == ["POST"]
      end
    end

    defp path(flow),
      do: "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}"

    test "a flow has a limit of calls, and wrong keys do not use it", %{flow: flow} do
      call(flow, "{}", [{"authorization", "Bearer wrong"}])
      BlackboexWeb.RateLimiterBackend.set("flow:#{flow.id}", :timer.minutes(1), 299)
      assert build_conn() |> webhook_post(flow, %{}) |> json_response(200)

      conn = webhook_post(build_conn(), flow, %{})
      assert json_response(conn, 429)
      assert [seconds] = get_resp_header(conn, "retry-after")
      assert String.to_integer(seconds) > 0
    end
  end

  describe "POST /webhooks/flows/:org_id/:project_id/:flow_slug" do
    setup [:setup_org_and_flow]

    test "returns 200 with output for sync flow", %{flow: flow} do
      flow = set_flow_active(flow, "sync")

      conn =
        build_conn() |> webhook_post(flow, %{"name" => "hello"})

      resp = json_response(conn, 200)
      assert resp["execution_id"]
      assert resp["duration_ms"]
      assert resp["output"]
    end

    test "returns 404 for invalid public flow reference", %{flow: flow} do
      conn =
        build_conn()
        |> put_req_header("content-type", "application/json")
        |> post(
          "/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/nonexistent-flow",
          %{}
        )

      assert json_response(conn, 404) == %{"error" => "not found"}
    end

    test "returns 422 for archived flow", %{flow: flow} do
      {:ok, flow} = Blackboex.Flows.update_flow(flow, %{status: "archived"})

      conn =
        build_conn() |> webhook_post(flow, %{})

      resp = json_response(conn, 422)
      assert resp["error"] =~ "not active"
    end

    test "returns 422 for draft flow", %{flow: flow} do
      flow = set_flow_definition(flow, "sync")
      # flow is draft by default
      assert flow.status == "draft"

      conn =
        build_conn() |> webhook_post(flow, %{})

      resp = json_response(conn, 422)
      assert resp["error"] =~ "not active"
    end

    test "returns 202 for async flow", %{flow: flow} do
      flow = set_flow_active(flow, "async")

      conn =
        build_conn() |> webhook_post(flow, %{"name" => "hello"})

      resp = json_response(conn, 202)
      assert resp["execution_id"]

      assert resp["status_url"] ==
               Blackboex.FlowExecutions.url(flow, resp["execution_id"])
    end

    test "says at once that an input is wrong, also in a flow that answers before it runs", ctx do
      fields = [%{"name" => "total", "type" => "integer", "required" => true}]
      flow = set_flow_active(ctx.flow, "async")
      start = &(&1["type"] == "start")
      path = ["nodes", Access.filter(start), "data", "payload_schema"]
      flow = set_definition!(flow, put_in(flow.definition, path, fields))

      resp = build_conn() |> webhook_post(flow, %{"total" => "x"}) |> json_response(422)
      assert resp["error"] =~ "total must be"
      assert Blackboex.FlowExecutions.get_execution(resp["execution_id"]).status == "failed"
      assert build_conn() |> webhook_post(flow, %{"total" => 1}) |> json_response(202)
    end

    test "returns 422 with error when code raises", %{flow: flow} do
      flow = set_flow_active_with_bad_code(flow)

      conn =
        build_conn() |> webhook_post(flow, %{"name" => "test"})

      resp = json_response(conn, 422)
      assert resp["error"]
      assert resp["execution_id"]
    end

    test "handles empty JSON body gracefully", %{flow: flow} do
      flow = set_flow_active(flow, "sync")

      conn =
        build_conn() |> webhook_post(flow, %{})

      # Should still execute (empty input is valid)
      resp = json_response(conn, 200)
      assert resp["execution_id"]
    end

    test "the execution has the project of the flow", %{flow: flow, org: _org} do
      flow = set_flow_active(flow, "sync")

      conn =
        build_conn() |> webhook_post(flow, %{"input" => "test"})

      resp = json_response(conn, 200)
      assert exec_id = resp["execution_id"]

      execution = Blackboex.FlowExecutions.get_execution(exec_id)
      assert execution.project_id == flow.project_id
    end
  end

  defp setup_org_and_flow(_context) do
    {user, org} = Blackboex.OrganizationsFixtures.user_and_org_fixture()
    flow = flow_fixture(%{user: user, org: org})
    %{user: user, org: org, flow: flow}
  end

  defp set_flow_active(flow, execution_mode) do
    flow = set_flow_definition(flow, execution_mode)
    {:ok, flow} = Blackboex.Flows.update_flow(flow, %{status: "active"})
    flow
  end

  defp set_flow_definition(flow, execution_mode) do
    definition = %{
      "version" => "1.0",
      "nodes" => [
        %{
          "id" => "n1",
          "type" => "start",
          "data" => %{"execution_mode" => execution_mode},
          "position" => %{"x" => 0, "y" => 0}
        },
        %{
          "id" => "n2",
          "type" => "end",
          "data" => %{},
          "position" => %{"x" => 200, "y" => 0}
        }
      ],
      "edges" => [
        %{
          "id" => "e1",
          "source" => "n1",
          "source_port" => 0,
          "target" => "n2",
          "target_port" => 0
        }
      ]
    }

    {:ok, flow} = Blackboex.Flows.update_definition(flow, definition)
    flow
  end

  defp set_flow_active_with_bad_code(flow) do
    definition = %{
      "version" => "1.0",
      "nodes" => [
        %{
          "id" => "n1",
          "type" => "start",
          "data" => %{"execution_mode" => "sync"},
          "position" => %{"x" => 0, "y" => 0}
        },
        %{
          "id" => "n2",
          "type" => "elixir_code",
          "data" => %{"code" => ~s|raise "boom"|},
          "position" => %{"x" => 200, "y" => 0}
        },
        %{
          "id" => "n3",
          "type" => "end",
          "data" => %{},
          "position" => %{"x" => 400, "y" => 0}
        }
      ],
      "edges" => [
        %{
          "id" => "e1",
          "source" => "n1",
          "source_port" => 0,
          "target" => "n2",
          "target_port" => 0
        },
        %{
          "id" => "e2",
          "source" => "n2",
          "source_port" => 0,
          "target" => "n3",
          "target_port" => 0
        }
      ]
    }

    {:ok, flow} = Blackboex.Flows.update_definition(flow, definition)
    {:ok, flow} = Blackboex.Flows.update_flow(flow, %{status: "active"})
    flow
  end

  describe "a form with files" do
    setup [:setup_org_and_flow]

    setup %{flow: flow} do
      schema = [
        %{"name" => "title", "type" => "string", "required" => true},
        %{"name" => "total", "type" => "float"},
        %{"name" => "paid", "type" => "boolean"},
        %{"name" => "code", "type" => "string"},
        %{"name" => "receipt", "type" => "file"},
        %{
          "name" => "photos",
          "type" => "array",
          "constraints" => %{"item_type" => "file"}
        }
      ]

      definition = linear_definition([], start: %{"payload_schema" => schema})

      {:ok, flow} =
        flow |> set_flow_active("sync") |> Blackboex.Flows.update_definition(definition)

      secret = {"authorization", "Bearer #{flow.webhook_secret}"}
      %{flow: flow, secret: secret}
    end

    # A real form, as other systems send it: `{name, text}` or `{name, file name, content}`
    defp form(parts) do
      parts =
        Enum.map(parts, fn
          {name, value} -> part(~s(name="#{name}"), value)
          {name, file, data} -> part(~s(name="#{name}"; filename="#{file}"), data)
        end)

      IO.iodata_to_binary([parts, "--limit--\r\n"])
    end

    defp part(params, data),
      do: ["--limit\r\nContent-Disposition: form-data; ", params, "\r\n\r\n", data, "\r\n"]

    defp send_form(flow, body, headers) do
      for(
        {name, value} <- headers,
        reduce: build_conn(),
        do: (conn -> put_req_header(conn, name, value))
      )
      |> put_req_header("content-type", "multipart/form-data; boundary=limit")
      |> post("/webhooks/flows/#{flow.organization_id}/#{flow.project_id}/#{flow.slug}", body)
    end

    test "starts the flow with each text as its type, and the files in the project", ctx do
      body =
        form([
          {"title", "Taxi"},
          {"total", "12.5"},
          {"paid", "true"},
          {"code", "007"},
          {"receipt", "taxi.png", png()},
          {"photos[]", "a.png", png()},
          {"photos[]", "b.png", png()}
        ])

      conn = send_form(ctx.flow, body, [ctx.secret])
      id = json_response(conn, 200)["execution_id"]
      input = Blackboex.FlowExecutions.get_execution(id).input
      assert %{"title" => "Taxi", "total" => 12.5, "paid" => true, "code" => "007"} = input
      assert %{"receipt" => %{"type" => "image/png"} = file, "photos" => [%{}, %{}]} = input
      stored = Blackboex.Files.get(ctx.flow.project_id, file["file_id"])
      assert %{source: "webhook", name: "taxi.png"} = stored
      assert Blackboex.Files.read(stored) == {:ok, png()}
    end

    test "a form without files has types too", %{flow: flow, secret: {name, secret}} do
      conn =
        build_conn()
        |> put_req_header(name, secret)
        |> put_req_header("content-type", "application/x-www-form-urlencoded")
        |> post(path(flow), "title=Taxi&total=12.5&paid=true&code=007")

      id = json_response(conn, 200)["execution_id"]

      assert Blackboex.FlowExecutions.get_execution(id).input ==
               %{"title" => "Taxi", "total" => 12.5, "paid" => true, "code" => "007"}
    end

    test "says when a file does not fit", ctx do
      body = form([{"title", "Taxi"}, {"receipt", "taxi.png", ""}])
      conn = send_form(ctx.flow, body, [ctx.secret])
      assert json_response(conn, 422)["error"] == "the file taxi.png is empty"

      large = :binary.copy("a", Blackboex.Files.max_size() + 1_000_001)
      conn = send_form(ctx.flow, form([{"receipt", "a.txt", large}]), [ctx.secret])
      assert json_response(conn, 413)["error"] == "the form is too large: 1 MB at most"
    end

    test "says when the form ends in the middle", ctx do
      body = "--limit\r\nContent-Disposition: form-data; name=\"title\"\r\n\r\nTa"
      conn = send_form(ctx.flow, body, [ctx.secret])
      assert json_response(conn, 422)["error"] == "the form is not complete"
    end

    test "a signature is not enough, because it does not have the files", ctx do
      mac = :crypto.mac(:hmac, :sha256, ctx.flow.webhook_secret, "")
      signature = {"x-hub-signature-256", "sha256=" <> Base.encode16(mac, case: :lower)}
      assert ctx.flow |> send_form(form([{"title", "Taxi"}]), [signature]) |> json_response(401)
    end
  end
end

defmodule Blackboex.FlowExecutor.Nodes.HttpRequestTest do
  use Blackboex.DataCase, async: true

  alias Blackboex.Files
  alias Blackboex.FlowExecutor.Nodes.HttpRequest

  # ---------------------------------------------------------------------------
  # Helpers
  # ---------------------------------------------------------------------------

  defp args_with(input, state \\ %{}),
    do: %{input: input, state: state}

  defp stub_response(status, body, headers \\ []) do
    Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
      conn_with_headers =
        conn
        |> Plug.Conn.put_resp_header("content-type", "application/json")
        |> then(
          &Enum.reduce(headers, &1, fn {k, v}, acc -> Plug.Conn.put_resp_header(acc, k, v) end)
        )

      Plug.Conn.send_resp(conn_with_headers, status, Jason.encode!(body))
    end)
  end

  defp test_plug_opts do
    [
      url: "http://example.com/api",
      method: "GET"
    ]
  end

  # ---------------------------------------------------------------------------
  # run/3 — happy paths
  # ---------------------------------------------------------------------------

  describe "run/3 — happy path" do
    test "GET request returns 200 with parsed body" do
      stub_response(200, %{"result" => "ok"})
      args = args_with(%{"id" => 1})
      opts = test_plug_opts()

      assert {:ok, %{output: output, state: state}} = HttpRequest.run(args, %{}, opts)
      assert output["status"] == 200
      assert output["body"] == %{"result" => "ok"}
      assert Map.has_key?(state, "http_response")
    end

    test "POST request with body template and interpolation" do
      stub_response(201, %{"created" => true})

      args = args_with(%{"name" => "Alice"}, %{"org" => "Acme"})

      opts =
        test_plug_opts() ++
          [
            method: "POST",
            url: "http://example.com/api/{{state.org}}",
            body_template: ~s({"user": "{{input.name}}"}),
            expected_status: [201]
          ]

      assert {:ok, %{output: output, state: state}} = HttpRequest.run(args, %{}, opts)
      assert output["status"] == 201
      assert output["body"] == %{"created" => true}
      assert state["http_response"]["status"] == 201
    end

    test "returns first argument when prev_result has input key" do
      stub_response(200, %{"ok" => true})
      args = %{input: "payload", state: %{}}
      opts = test_plug_opts()

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      assert output["status"] == 200
    end

    test "duration_ms is non-negative integer in result" do
      stub_response(200, %{})
      args = args_with("input")
      opts = test_plug_opts()

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      assert is_integer(output["duration_ms"])
      assert output["duration_ms"] >= 0
    end
  end

  # ---------------------------------------------------------------------------
  # run/3 — unexpected status
  # ---------------------------------------------------------------------------

  describe "run/3 — unexpected status" do
    test "returns error for 404" do
      stub_response(404, %{"error" => "not found"})
      args = args_with("x")
      opts = test_plug_opts() ++ [expected_status: [200]]

      assert {:error, error} = HttpRequest.run(args, %{}, opts)
      assert error == ~s|HTTP 404: the step expected 200. It said: {"error":"not found"}|
    end

    test "returns error for 500" do
      stub_response(500, %{"error" => "server error"})
      args = args_with("x")
      opts = test_plug_opts() ++ [expected_status: [200]]

      assert {:error, "HTTP 500:" <> _} = HttpRequest.run(args, %{}, opts)
    end

    test "any 2xx is a success when the person chose none" do
      for {status, result} <- [{200, :ok}, {202, :ok}, {204, :ok}, {302, :error}, {404, :error}] do
        stub_response(status, %{})
        assert {^result, _answer} = HttpRequest.run(args_with(%{}), %{}, test_plug_opts())
      end
    end

    test "accepts both 200 and 201 when listed in expected_status" do
      stub_response(201, %{"created" => true})
      args = args_with("x")
      opts = test_plug_opts() ++ [expected_status: [200, 201]]

      assert {:ok, _} = HttpRequest.run(args, %{}, opts)
    end
  end

  describe "retry?/1" do
    test "a timeout, a lost connection or a busy server can work later" do
      for reason <- [
            "HTTP request timed out after 10000ms",
            "HTTP request failed: %Req.TransportError{reason: :econnrefused}",
            "HTTP 408: unexpected status",
            "HTTP 429: unexpected status",
            "HTTP 500: unexpected status",
            "HTTP 503: unexpected status"
          ],
          do: assert(HttpRequest.retry?(reason))
    end

    test "a refused request would fail again" do
      for reason <- ["HTTP 400: bad request", "HTTP 404: not found", "some other error"],
          do: refute(HttpRequest.retry?(reason))
    end

    test "a transport timeout gives the error that is tried again" do
      Req.Test.stub(Blackboex.FlowHttpStub, &Req.Test.transport_error(&1, :timeout))

      assert {:error, "HTTP request timed out" <> _ = reason} =
               HttpRequest.run(args_with("x"), %{}, test_plug_opts())

      assert HttpRequest.retry?(reason)
    end
  end

  describe "idempotency key" do
    @context %{execution_id: "exec", node_id: "n2"}

    setup do
      test_pid = self()

      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        send(test_pid, {:key, Plug.Conn.get_req_header(conn, "idempotency-key")})
        Req.Test.json(conn, %{})
      end)
    end

    defp key(method, headers \\ %{}) do
      options = [url: "http://example.com", method: method, headers: headers]
      assert {:ok, _result} = HttpRequest.run(args_with("x"), @context, options)
      assert_received {:key, key}
      key
    end

    test "POST and PATCH have one that is the same each time the node runs" do
      assert key("POST") == ["exec-n2"]
      assert key("POST") == ["exec-n2"]
      assert key("PATCH") == ["exec-n2"]
    end

    test "the other methods are safe to repeat and have none" do
      for method <- ["GET", "PUT", "DELETE"], do: assert(key(method) == [])
    end

    test "the one of the user stays" do
      assert key("POST", %{"Idempotency-Key" => "mine"}) == ["mine"]
    end
  end

  # ---------------------------------------------------------------------------
  # auth headers
  # ---------------------------------------------------------------------------

  describe "auth — bearer token" do
    test "adds Authorization: Bearer header" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        auth = Plug.Conn.get_req_header(conn, "authorization")
        body = Jason.encode!(%{"auth" => auth})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with("x")

      opts =
        test_plug_opts() ++
          [
            auth_type: "bearer",
            auth_config: %{"token" => "my-secret-token"}
          ]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["auth"] == ["Bearer my-secret-token"]
    end
  end

  describe "auth — basic" do
    test "adds Authorization: Basic header" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        auth = Plug.Conn.get_req_header(conn, "authorization")
        body = Jason.encode!(%{"auth" => auth})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with("x")

      opts =
        test_plug_opts() ++
          [
            auth_type: "basic",
            auth_config: %{"username" => "user", "password" => "pass"}
          ]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      expected = Base.encode64("user:pass")
      assert decoded["auth"] == ["Basic #{expected}"]
    end
  end

  describe "auth — api_key" do
    test "adds custom key header" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        key_val = Plug.Conn.get_req_header(conn, "x-api-key")
        body = Jason.encode!(%{"key" => key_val})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with("x")

      opts =
        test_plug_opts() ++
          [
            auth_type: "api_key",
            auth_config: %{"key_name" => "x-api-key", "key_value" => "secret"}
          ]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["key"] == ["secret"]
    end
  end

  describe "auth — none" do
    test "no Authorization header added" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        auth = Plug.Conn.get_req_header(conn, "authorization")
        body = Jason.encode!(%{"auth" => auth})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with("x")
      opts = test_plug_opts() ++ [auth_type: "none"]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["auth"] == []
    end
  end

  # ---------------------------------------------------------------------------
  # interpolation
  # ---------------------------------------------------------------------------

  describe "interpolation" do
    test "replaces {{state.var}} and {{input.field}} in URL" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        # Capture the actual path that was requested
        body = Jason.encode!(%{"path" => conn.request_path})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with(%{"user_id" => "42"}, %{"org" => "acme"})

      opts = [
        url: "http://example.com/{{state.org}}/users/{{input.user_id}}",
        method: "GET"
      ]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["path"] == "/acme/users/42"
    end

    test "leaves unmatched placeholders as-is" do
      stub_response(200, %{"ok" => true})
      args = args_with(%{}, %{})

      opts =
        test_plug_opts() ++
          [
            body_template: ~s({"x": "{{input.missing}}"}),
            method: "POST"
          ]

      assert {:ok, _} = HttpRequest.run(args, %{}, opts)
    end
  end

  # ---------------------------------------------------------------------------
  # undo/4
  # ---------------------------------------------------------------------------

  describe "env var interpolation (pre-resolved by EnvResolver)" do
    # These tests mirror what production sees AFTER FlowExecutor.EnvResolver
    # walks the raw definition and substitutes {{env.X}} placeholders with
    # plaintext values. HttpRequest itself does not evaluate {{env.X}} at
    # runtime — only {{state.X}} / {{input.X}} — so the env values must
    # already be substituted in :url / :body_template / :headers by the time
    # run/3 is called.

    test "resolved {{env.TOKEN}} in Authorization header is sent as-is" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        auth = Plug.Conn.get_req_header(conn, "authorization")
        body = Jason.encode!(%{"auth" => auth})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with("x")

      # Simulate post-EnvResolver: the literal token is already embedded.
      opts =
        test_plug_opts() ++
          [headers: %{"authorization" => "Bearer super-secret-token"}]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["auth"] == ["Bearer super-secret-token"]
    end

    test "resolved env value in URL path reaches server intact" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        body = Jason.encode!(%{"path" => conn.request_path})
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with(%{})

      # URL after EnvResolver: {{env.BASE}} -> "/resolved"
      opts = [
        method: "GET",
        url: "http://example.com/resolved/items"
      ]

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)
      decoded = Jason.decode!(output["body"])
      assert decoded["path"] == "/resolved/items"
    end

    test "mixed resolved env + runtime state/input interpolation" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        {:ok, body, _conn} = Plug.Conn.read_body(conn)
        Plug.Conn.send_resp(conn, 200, body)
      end)

      args = args_with(%{"id" => "42"}, %{"org" => "acme"})

      # The :body_template still has state/input placeholders; env is already
      # resolved by EnvResolver into the literal "TOKEN-abc".
      opts =
        Keyword.merge(test_plug_opts(),
          method: "POST",
          body_template: ~s({"token": "TOKEN-abc", "id": "{{input.id}}", "org": "{{state.org}}"}),
          expected_status: [200]
        )

      assert {:ok, %{output: output}} = HttpRequest.run(args, %{}, opts)

      decoded = Jason.decode!(output["body"])
      assert decoded["token"] == "TOKEN-abc"
      assert decoded["id"] == "42"
      assert decoded["org"] == "acme"
    end
  end

  describe "undo/4" do
    test "returns :ok when no undo_config provided" do
      args = %{input: %{}, state: %{}}

      assert :ok = HttpRequest.undo(%{}, args, %{}, [])
    end

    test "returns :ok for empty undo_config" do
      args = %{input: %{}, state: %{}}

      assert :ok = HttpRequest.undo(%{}, args, %{}, undo_config: %{})
    end

    test "knows the answer of the call, and uses its headers and authentication" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        assert conn.request_path == "/orders/42"
        assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer abc"]
        assert Plug.Conn.get_req_header(conn, "x-shop") == ["north"]
        Plug.Conn.send_resp(conn, 204, "")
      end)

      opts = [
        headers: %{"x-shop" => "{{input.shop}}"},
        auth_type: "bearer",
        auth_config: %{"token" => "abc"},
        undo_config: %{
          "method" => "DELETE",
          "url" => "http://example.com/orders/{{result.body.id}}"
        }
      ]

      args = args_with(%{"shop" => "north"})
      assert :ok = HttpRequest.undo(%{"body" => %{"id" => 42}}, args, %{}, opts)
    end

    test "says when the other system refuses it" do
      stub_response(403, %{"error" => "no"})
      opts = [undo_config: %{"method" => "DELETE", "url" => "http://example.com/a"}]

      assert {:error, "HTTP 403: the step expected a 2xx" <> _} =
               HttpRequest.undo(%{}, args_with(%{}), %{}, opts)
    end

    test "makes undo HTTP request when config provided" do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        assert conn.method == "DELETE"
        Plug.Conn.send_resp(conn, 204, "")
      end)

      args = %{input: %{}, state: %{}}

      opts = [
        undo_config: %{"method" => "DELETE", "url" => "http://example.com/resource/123"}
      ]

      assert :ok = HttpRequest.undo(%{}, args, %{}, opts)
    end
  end

  describe "the private network" do
    test "is refused, and not tried again" do
      for url <- ["http://169.254.169.254/latest", "http://db.internal:5432"] do
        options = [url: url, method: "GET"]

        assert {:error, message} =
                 HttpRequest.run(args_with(%{}), %{}, options)

        assert message =~ "is in the private network of the server"
        refute HttpRequest.retry?(message)
      end
    end
  end

  describe "a body of JSON" do
    defp sent(template, input, headers \\ %{}) do
      test = self()

      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        send(test, {:sent, body, Plug.Conn.get_req_header(conn, "content-type")})
        Plug.Conn.send_resp(conn, 200, "")
      end)

      opts = [
        url: "http://example.com",
        method: "POST",
        body_template: template,
        headers: headers
      ]

      assert {:ok, _result} = HttpRequest.run(args_with(input), %{}, opts)
      assert_received {:sent, body, type}
      {body, type}
    end

    test "says that it is JSON, and the values do not break it" do
      input = %{"name" => ~s|Ana "Bia"\nSilva|, "total" => 12.5, "tags" => ["a", "b"]}
      template = ~S|{"who": "{{input.name}}", "total": {{input.total}}, "tags": {{input.tags}}}|

      assert {body, ["application/json"]} = sent(template, input)

      assert Jason.decode!(body) == %{
               "who" => input["name"],
               "total" => 12.5,
               "tags" => ["a", "b"]
             }
    end

    test "a quote that is part of a text does not end it" do
      template = ~S|{"a": "say \"{{input.name}}\"", "b": "{{input.name}}"}|
      assert {body, _type} = sent(template, %{"name" => ~s|"x"|})
      assert Jason.decode!(body) == %{"a" => ~s|say ""x""|, "b" => ~s|"x"|}
    end

    test "a text stays as it is, and the type of the person too" do
      assert {~s|Hi "Ana"|, []} = sent("Hi {{input.name}}", %{"name" => ~s|"Ana"|})

      assert {_body, ["application/vnd.api+json"]} =
               sent("{}", %{}, %{"Content-Type" => "application/vnd.api+json"})
    end
  end

  describe "files" do
    setup do
      file = file_fixture(%{name: "photo.png", content: png()})

      %{
        photo: file,
        context: %{project_id: file.project_id},
        arguments: args_with(%{"photo" => Files.reference(file), "title" => "Trip"})
      }
    end

    defp post(options), do: [url: "http://example.com/up", method: "POST"] ++ options

    defp answer_with(content, headers) do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        headers
        |> Enum.reduce(conn, fn {k, v}, conn -> Plug.Conn.put_resp_header(conn, k, v) end)
        |> Plug.Conn.send_resp(200, content)
      end)
    end

    test "sends one file as the body", ctx do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        assert Plug.Conn.get_req_header(conn, "content-type") == ["image/png"]
        {:ok, body, conn} = Plug.Conn.read_body(conn)
        assert body == png()
        Req.Test.json(conn, %{})
      end)

      options = post(body_type: "file", body_file: "{{input.photo}}")
      assert {:ok, _result} = HttpRequest.run(ctx.arguments, ctx.context, options)
    end

    test "a GET never sends the body that another method had", ctx do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        assert {:ok, "", conn} = Plug.Conn.read_body(conn)
        Req.Test.json(conn, %{})
      end)

      for options <- [[body_template: "{}"], [body_type: "file", body_file: "{{input.none}}"]] do
        options = Keyword.put(post(options), :method, "GET")
        assert {:ok, _result} = HttpRequest.run(ctx.arguments, ctx.context, options)
      end
    end

    test "keeps the type that the person wrote", ctx do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        assert Plug.Conn.get_req_header(conn, "content-type") == ["image/special"]
        Req.Test.json(conn, %{})
      end)

      options =
        post(
          body_type: "file",
          body_file: "{{input.photo}}",
          headers: %{"Content-Type" => "image/special"}
        )

      assert {:ok, _result} = HttpRequest.run(ctx.arguments, ctx.context, options)
    end

    test "sends a form with fields and files", ctx do
      Req.Test.stub(Blackboex.FlowHttpStub, fn conn ->
        parser = Plug.Parsers.init(parsers: [:multipart])
        assert %{"title" => "My Trip", "file" => upload} = Plug.Parsers.call(conn, parser).params
        assert %{filename: "photo.png", content_type: "image/png", path: path} = upload
        assert File.read!(path) == png()
        Req.Test.json(conn, %{})
      end)

      parts = [
        %{"name" => "title", "value" => "My {{input.title}}"},
        %{"name" => "file", "value" => "{{input.photo}}"}
      ]

      assert {:ok, _result} =
               HttpRequest.run(
                 ctx.arguments,
                 ctx.context,
                 post(body_type: "form", body_parts: parts)
               )
    end

    test "never sends a file of another project, or something that is not one", ctx do
      options = post(body_type: "file", body_file: "{{input.photo}}")
      other = %{project_id: project_fixture().id}
      assert {:error, error} = HttpRequest.run(ctx.arguments, other, options)
      assert error == "there is no file in {{input.photo}}"

      options = post(body_type: "file", body_file: "{{input.title}}")
      assert {:error, error} = HttpRequest.run(ctx.arguments, ctx.context, options)
      assert error == "there is no file in {{input.title}}"
    end

    test "an answer that is not a text becomes a file", ctx do
      answer_with(pdf(), [
        {"content-type", "application/pdf"},
        {"content-disposition", ~s(attachment; filename="invoice.pdf")}
      ])

      assert {:ok, %{output: %{"body" => body}, state: state}} =
               HttpRequest.run(ctx.arguments, ctx.context, test_plug_opts())

      assert %{"name" => "invoice.pdf", "type" => "application/pdf"} = body
      assert state["http_response"]["body"] == body
      file = Files.get(ctx.photo.project_id, body["file_id"])
      assert file.source == "flow"
      assert Files.read(file) == {:ok, pdf()}

      # Without a name, the end of the address
      answer_with(png(), [{"content-type", "image/png"}])

      assert {:ok, %{output: %{"body" => %{"name" => "api.png"}}}} =
               HttpRequest.run(ctx.arguments, ctx.context, test_plug_opts())
    end

    test "a redirect to an image: the name is of the address that answered", ctx do
      Req.Test.stub(Blackboex.FlowHttpStub, fn
        %{request_path: "/go"} = conn ->
          conn
          |> Plug.Conn.put_resp_header("location", "http://example.com/logo.png")
          |> Plug.Conn.send_resp(302, "")

        conn ->
          conn
          |> Plug.Conn.put_resp_header("content-type", "image/png")
          |> Plug.Conn.send_resp(200, png())
      end)

      options = [url: "http://example.com/go", method: "GET"]
      assert {:ok, %{output: output}} = HttpRequest.run(args_with(%{}), ctx.context, options)
      assert output["body"]["name"] == "logo.png"
      assert output["headers"]["content-type"] == "image/png"
    end

    test "a text stays a text, and a file that is too large says so", ctx do
      answer_with("a,b", [{"content-type", "text/csv"}])

      assert {:ok, %{output: %{"body" => "a,b"}}} =
               HttpRequest.run(ctx.arguments, ctx.context, test_plug_opts())

      answer_with(png() <> :binary.copy("a", Files.max_size()), [{"content-type", "image/png"}])

      assert {:error, "the file api.png is larger than 1 MB"} =
               HttpRequest.run(ctx.arguments, ctx.context, test_plug_opts())
    end
  end
end

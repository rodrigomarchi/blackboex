defmodule BlackboexWeb.Plugs.DynamicApiRouterTest do
  use BlackboexWeb.ConnCase, async: false

  @moduletag :integration

  alias Blackboex.Apis
  alias Blackboex.Apis.Keys
  alias Blackboex.Apis.Registry
  alias Blackboex.ArtifactProposals
  alias Blackboex.CodeGen.Compiler

  # An API that is not published answers only to who has access to its project
  setup %{conn: conn} do
    Registry.clear()

    user = user_fixture()

    {:ok, %{organization: org}} =
      Blackboex.Organizations.create_organization(user, %{name: "Test Org", slug: "testorg"})

    %{conn: log_in_user(conn, user), user: user, org: org}
  end

  defp create_and_compile_api(org, user, attrs \\ %{}) do
    default_source = """
    def handle(params) do
      a = Map.get(params, "a", 0)
      b = Map.get(params, "b", 0)
      %{result: a + b}
    end
    """

    source_code = Map.get(attrs, :source_code, default_source)

    defaults = %{
      name: "Calculator API",
      slug: "calculator",
      template_type: "computation",
      organization_id: org.id,
      project_id: Blackboex.Projects.get_default_project(org.id).id,
      user_id: user.id
    }

    api_attrs = defaults |> Map.merge(Map.drop(attrs, [:source_code]))
    {:ok, api} = Apis.create_api(api_attrs)

    Apis.upsert_files(api, [
      %{path: "/src/handler.ex", content: source_code, file_type: "source"}
    ])

    {:ok, module} = Compiler.compile(api, source_code)
    {:ok, api} = Apis.update_api(api, %{status: "compiled"})

    Registry.register(api.id, module)

    on_exit(fn -> Compiler.unload(module) end)

    {api, module}
  end

  describe "requests to /api/:username/:slug" do
    test "returns 200 for compiled API", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/calculator", Jason.encode!(%{"a" => 1, "b" => 2}))

      assert json_response(conn, 200) == %{"result" => 3}
    end

    test "returns 404 for nonexistent API", %{conn: conn} do
      conn = get(conn, "/api/nobody/nothing")

      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "returns 404 for draft API", %{conn: conn, org: org, user: user} do
      {:ok, api} =
        Apis.create_api(%{
          name: "Draft API",
          slug: "draft-api",
          template_type: "computation",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      # Draft APIs are NOT registered in Registry
      assert api.status == "draft"

      conn = get(conn, "/api/testorg/draft-api")
      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "returns valid JSON response", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/calculator", Jason.encode!(%{"a" => 5, "b" => 10}))

      response = json_response(conn, 200)
      assert is_map(response)
      assert response["result"] == 15
    end

    test "returns 500 for handler errors", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user, %{
        name: "Error API",
        slug: "error-api",
        source_code: """
        def handle(_params) do
          raise "intentional error"
        end
        """
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/error-api", Jason.encode!(%{}))

      response = json_response(conn, 500)
      assert response["error"] =~ "execution" or response["error"] =~ "handler error"
    end

    test "returns 404 for /api with no segments", %{conn: conn} do
      conn = get(conn, "/api")
      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "returns 404 for /api/username with only one segment", %{conn: conn} do
      conn = get(conn, "/api/testorg")
      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "sub-path is forwarded correctly to module", %{conn: conn, org: org, user: user} do
      # CRUD APIs use sub-paths like /:id
      create_and_compile_api(org, user, %{
        name: "CRUD API",
        slug: "crud-api",
        template_type: "crud",
        source_code: """
        def handle_list(_params), do: %{items: []}
        def handle_get(id, _params), do: %{id: id}
        def handle_create(params), do: %{created: true, data: params}
        def handle_update(id, params), do: %{id: id, data: params}
        def handle_delete(id), do: %{id: id, deleted: true}
        """
      })

      conn = get(conn, "/api/testorg/crud-api/some-item-id")
      assert json_response(conn, 200)["id"] == "some-item-id"
    end

    test "POST with invalid JSON raises ParseError (caught by Endpoint)", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user)

      # Malformed JSON is caught by Phoenix Endpoint's Plug.Parsers before
      # reaching DynamicApiRouter — this is standard Phoenix behavior
      assert_raise Plug.Parsers.ParseError, fn ->
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/calculator", "not valid json{{{")
      end
    end

    test "GET /api/:username/:slug returns info for computation API", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user)

      conn = get(conn, "/api/testorg/calculator")

      assert json_response(conn, 200) == %{"status" => "ok", "type" => "computation"}
    end
  end

  # ── shutting down ────────────────────────────────────────────

  describe "shutting down" do
    test "returns 503 when registry is shutting down", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      # Put registry in shutdown mode
      :persistent_term.put(:api_registry_shutting_down, true)

      on_exit(fn ->
        :persistent_term.put(:api_registry_shutting_down, false)
      end)

      conn = get(conn, "/api/testorg/calculator")
      assert json_response(conn, 503) == %{"error" => "Service is shutting down"}

      # Restore immediately for remaining tests in this run
      :persistent_term.put(:api_registry_shutting_down, false)
    end
  end

  # ── docs paths ───────────────────────────────────────────────

  describe "an API that is not published" do
    setup %{org: org, user: user} do
      {api, _module} = create_and_compile_api(org, user)
      %{api: api}
    end

    test "does not exist for who is not logged in" do
      for path <- ["", "/docs", "/openapi.json", "/openapi.yaml"] do
        conn = get(build_conn(), "/api/testorg/calculator" <> path)
        assert json_response(conn, 404) == %{"error" => "API not found"}
      end
    end

    test "does not exist for users of other organizations" do
      {other_user, _org} = user_and_org_fixture()
      conn = build_conn() |> log_in_user(other_user) |> get("/api/testorg/calculator")
      assert json_response(conn, 404)
    end

    test "answers to a member only with access to the project", %{org: org, api: api} do
      member = user_fixture()
      org_member_fixture(%{org: org, user: member, role: :member})
      path = "/api/testorg/calculator"
      assert build_conn() |> log_in_user(member) |> get(path) |> json_response(404)

      project = Blackboex.Projects.get_project(org.id, api.project_id)
      project_membership_fixture(%{project: project, user: member, role: :viewer})
      assert build_conn() |> log_in_user(member) |> get(path) |> json_response(200)
    end

    test "answers to everyone once it is published", %{api: api} do
      {:ok, _api} = Apis.update_api(api, %{status: "published", requires_auth: false})
      assert build_conn() |> get("/api/testorg/calculator") |> json_response(200)
    end
  end

  describe "docs paths" do
    test "GET /api/:org/:slug/docs serves Swagger UI", %{conn: conn, org: org, user: user} do
      {api, _module} = create_and_compile_api(org, user)
      # Ensure API has some documentation
      Apis.update_api(api, %{documentation_md: "# Calculator\nAdds numbers."})

      conn = get(conn, "/api/testorg/calculator/docs")

      # Swagger UI returns HTML
      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "text/html"
    end

    test "GET /api/:org/:slug/openapi.json returns JSON spec", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user)

      conn = get(conn, "/api/testorg/calculator/openapi.json")

      assert conn.status == 200
      assert get_resp_header(conn, "content-type") |> hd() =~ "application/json"
    end

    test "GET /api/:org/:slug/openapi.yaml returns YAML spec", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user)

      conn = get(conn, "/api/testorg/calculator/openapi.yaml")

      assert conn.status == 200
    end
  end

  # ��─ handler edge cases ───────────────────────────────────────

  describe "handler edge cases" do
    test "returns appropriate error for handler returning non-standard response", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user, %{
        name: "Nil API",
        slug: "nil-api",
        source_code: """
        def handle(_params) do
          nil
        end
        """
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/nil-api", Jason.encode!(%{}))

      # Should get a response (either 200 with nil-ish body or 500)
      assert conn.status in [200, 500]
    end

    test "handler return value is serialized as-is (status field is data, not HTTP status)", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user, %{
        name: "Status Map API",
        slug: "status-map-api",
        source_code: """
        def handle(_params) do
          %{status: 422, body: %{error: "Validation failed"}}
        end
        """
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/status-map-api", Jason.encode!(%{}))

      # Module builder hardcodes HTTP 200 — handler's :status key is just data
      response = json_response(conn, 200)
      assert response["status"] == 422
      assert response["body"]["error"] == "Validation failed"
    end

    test "handles empty JSON body", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/calculator", Jason.encode!(%{}))

      # Empty params: a and b default to 0
      assert json_response(conn, 200) == %{"result" => 0}
    end

    test "returns 404 for nonexistent org slug", %{conn: conn} do
      conn = get(conn, "/api/nonexistent-org/some-api")
      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "returns 404 for valid org but nonexistent slug", %{conn: conn, org: _org} do
      conn = get(conn, "/api/testorg/nonexistent-api")
      assert json_response(conn, 404) == %{"error" => "API not found"}
    end
  end

  # ── on-demand compilation ────────────────────────────────────

  describe "on-demand compilation from DB" do
    test "compiles and serves API not in registry", %{conn: conn, org: org, user: user} do
      # Create a compiled API but DON'T register it in the registry
      {:ok, api} =
        Apis.create_api(%{
          name: "Unregistered API",
          slug: "unregistered-api",
          template_type: "computation",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          user_id: user.id
        })

      unregistered_source = """
      def handle(_params) do
        %{hello: "world"}
      end
      """

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: unregistered_source, file_type: "source"}
      ])

      {:ok, _api} = Apis.update_api(api, %{status: "compiled"})

      # Don't register — DynamicApiRouter should compile on-demand
      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/unregistered-api", Jason.encode!(%{}))

      assert json_response(conn, 200) == %{"hello" => "world"}
    end
  end

  # ── rate limiting ─────────────────────────────────────────────────────────────

  describe "rate limiting" do
    test "returns 429 when draft IP rate limit is exceeded", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      unique_last_octet = System.unique_integer([:positive]) |> rem(200) |> Kernel.+(1)
      ip = {192, 168, unique_last_octet, 1}

      # Exhaust the draft IP limit (20 req/min)
      for _ <- 1..20 do
        get(%{conn | remote_ip: ip}, "/api/testorg/calculator")
      end

      conn = %{conn | remote_ip: ip}
      conn = get(conn, "/api/testorg/calculator")

      assert conn.status == 429
      response = json_response(conn, 429)
      assert response["error"] == "Rate limit exceeded"
      assert is_integer(response["retry_after"])
    end

    test "returns retry-after header when rate limited", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user)

      unique_last_octet = System.unique_integer([:positive]) |> rem(200) |> Kernel.+(1)
      ip = {172, 16, unique_last_octet, 2}

      # Exhaust draft limit
      for _ <- 1..20 do
        get(%{conn | remote_ip: ip}, "/api/testorg/calculator")
      end

      conn = %{conn | remote_ip: ip}
      conn = get(conn, "/api/testorg/calculator")

      # Status may be 429 if limit still active
      if conn.status == 429 do
        retry_after = get_resp_header(conn, "retry-after")
        assert length(retry_after) == 1
        assert String.to_integer(hd(retry_after)) >= 0
      else
        assert conn.status == 200
      end
    end
  end

  # ── authentication ────────────────────────────────────────────────────────────

  describe "authentication for published APIs" do
    defp create_published_api(org, user, attrs \\ %{}) do
      default_source = """
      def handle(_params) do
        %{result: "published"}
      end
      """

      source_code = Map.get(attrs, :source_code, default_source)

      defaults = %{
        name: "Published API",
        slug: "published-api",
        template_type: "computation",
        organization_id: org.id,
        project_id: Blackboex.Projects.get_default_project(org.id).id,
        user_id: user.id,
        requires_auth: true
      }

      api_attrs = defaults |> Map.merge(Map.drop(attrs, [:source_code]))
      {:ok, api} = Apis.create_api(api_attrs)

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: source_code, file_type: "source"}
      ])

      {:ok, module} = Compiler.compile(api, source_code)
      {:ok, api} = Apis.update_api(api, %{status: "published"})

      Registry.register(api.id, module, requires_auth: api.requires_auth)

      on_exit(fn -> Compiler.unload(module) end)
      api
    end

    test "returns 401 with missing_key message when no API key provided", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_published_api(org, user)

      conn = get(conn, "/api/testorg/published-api")

      assert conn.status == 401
      response = json_response(conn, 401)
      assert response["error"] == "API key required"
      assert response["hint"] =~ "Authorization"
    end

    test "returns 401 with invalid message for wrong API key", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_published_api(org, user)

      conn =
        conn
        |> put_req_header("authorization", "Bearer bb_live_invalidkeyxxxxxxxxxxxxxxxxxxxx")
        |> get("/api/testorg/published-api")

      assert conn.status == 401
      assert json_response(conn, 401)["error"] == "Invalid API key"
    end

    test "enforces the rate limit configured on the API key", %{conn: conn, org: org, user: user} do
      {api, module} = create_and_compile_api(org, user, %{slug: "limited", name: "Limited"})
      {:ok, api} = Apis.update_api(api, %{status: "published", requires_auth: true})

      Registry.register(api.id, module, requires_auth: true)
      {plain_key, _api_key} = api_key_fixture(api, %{rate_limit: 1})

      call = fn ->
        conn
        |> put_req_header("content-type", "application/json")
        |> put_req_header("authorization", "Bearer #{plain_key}")
        |> post("/api/testorg/limited", Jason.encode!(%{"a" => 1, "b" => 2}))
      end

      assert json_response(call.(), 200)

      denied = call.()
      assert %{"error" => "Rate limit exceeded"} = json_response(denied, 429)
      assert [_seconds] = get_resp_header(denied, "retry-after")
    end

    test "returns 200 for published API with valid API key", %{
      conn: conn,
      org: org,
      user: user
    } do
      api = create_published_api(org, user)
      {:ok, plain_key, _api_key} = Keys.create_key(api, %{label: "Test", organization_id: org.id})

      conn =
        conn
        |> put_req_header("authorization", "Bearer #{plain_key}")
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/published-api", Jason.encode!(%{}))

      assert json_response(conn, 200) == %{"result" => "published"}
    end

    test "returns 401 for revoked API key", %{conn: conn, org: org, user: user} do
      api = create_published_api(org, user)

      {:ok, plain_key, api_key} =
        Keys.create_key(api, %{label: "Revocable", organization_id: org.id})

      {:ok, _} = Keys.revoke_key(api_key)

      conn =
        conn
        |> put_req_header("authorization", "Bearer #{plain_key}")
        |> get("/api/testorg/published-api")

      assert conn.status == 401
      assert json_response(conn, 401)["error"] == "API key has been revoked"
    end

    test "returns 401 for expired API key", %{conn: conn, org: org, user: user} do
      api = create_published_api(org, user)

      {:ok, plain_key, _} =
        Keys.create_key(api, %{
          label: "Expired",
          organization_id: org.id,
          project_id: Blackboex.Projects.get_default_project(org.id).id,
          expires_at: DateTime.add(DateTime.utc_now(), -3600)
        })

      conn =
        conn
        |> put_req_header("authorization", "Bearer #{plain_key}")
        |> get("/api/testorg/published-api")

      assert conn.status == 401
      assert json_response(conn, 401)["error"] == "API key has expired"
    end

    test "returns 200 for published API with requires_auth false (no key needed)", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_published_api(org, user, %{
        name: "Public API",
        slug: "public-api",
        requires_auth: false
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/public-api", Jason.encode!(%{}))

      assert json_response(conn, 200) == %{"result" => "published"}
    end

    test "accepts API key via X-API-Key header", %{conn: conn, org: org, user: user} do
      api = create_published_api(org, user)
      {:ok, plain_key, _} = Keys.create_key(api, %{label: "XKey", organization_id: org.id})

      conn =
        conn
        |> put_req_header("x-api-key", plain_key)
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/published-api", Jason.encode!(%{}))

      assert json_response(conn, 200) == %{"result" => "published"}
    end
  end

  describe "accepted API artifact proposal runtime promotion" do
    test "updates the registered published API runtime for legacy and project routes", %{
      conn: conn,
      org: org,
      user: user
    } do
      old_source = """
      def handle(_params) do
        %{version: 1}
      end
      """

      new_source = """
      def handle(_params) do
        %{version: 2}
      end
      """

      api =
        create_published_api(org, user, %{
          name: "Editable Runtime API",
          slug: "editable-runtime-api",
          requires_auth: false,
          source_code: old_source
        })

      proposal =
        api_artifact_proposal_fixture(api, %{
          user_id: user.id,
          summary: "Return version 2",
          files: [
            %{path: "/src/handler.ex", content: new_source, file_type: "source"}
          ]
        })

      assert invoke_api(conn, "/api/#{org.slug}/#{api.slug}") == %{"version" => 1}

      assert {:ok, %{proposal: %{status: "accepted"}}} =
               ArtifactProposals.accept_proposal(org.id, proposal.id, %{user_id: user.id})

      assert Blackboex.Repo.reload!(api).status == "published"
      assert invoke_api(build_conn(), "/api/#{org.slug}/#{api.slug}") == %{"version" => 2}

      project = Blackboex.Projects.get_default_project(org.id)
      assert {:ok, _module, _metadata} = Registry.lookup(api.id)

      assert invoke_api(build_conn(), "/api/#{org.slug}/#{project.slug}/#{api.slug}") == %{
               "version" => 2
             }
    end

    test "compile failure leaves files proposal versions and runtime unchanged", %{
      conn: conn,
      org: org,
      user: user
    } do
      old_source = """
      def handle(_params) do
        %{version: 1}
      end
      """

      invalid_source = """
      def handle(_params) do
        System.cmd("echo", ["blocked"])
        %{version: 2}
      end
      """

      api =
        create_published_api(org, user, %{
          name: "Compile Failure API",
          slug: "compile-failure-api",
          requires_auth: false,
          source_code: old_source
        })

      proposal =
        api_artifact_proposal_fixture(api, %{
          user_id: user.id,
          summary: "Use blocked code",
          files: [
            %{path: "/src/handler.ex", content: invalid_source, file_type: "source"}
          ]
        })

      assert invoke_api(conn, "/api/#{org.slug}/#{api.slug}") == %{"version" => 1}

      assert {:error, :compilation_failed} =
               ArtifactProposals.accept_proposal(org.id, proposal.id, %{user_id: user.id})

      assert Apis.get_file(api.id, "/src/handler.ex").content == old_source
      assert Apis.list_versions(api.id) == []
      assert ArtifactProposals.get_proposal(org.id, proposal.id).status == "pending"
      assert Blackboex.Repo.reload!(api).status == "published"
      assert invoke_api(build_conn(), "/api/#{org.slug}/#{api.slug}") == %{"version" => 1}
    end
  end

  defp invoke_api(conn, path) do
    conn
    |> put_req_header("content-type", "application/json")
    |> post(path, Jason.encode!(%{}))
    |> json_response(200)
  end

  # ── error sanitization ────────────────────────────────────────────────────────

  describe "error sanitization" do
    test "strips internal module paths from exception detail", %{
      conn: conn,
      org: org,
      user: user
    } do
      create_and_compile_api(org, user, %{
        name: "Exception API",
        slug: "exception-api",
        source_code: """
        def handle(_params) do
          raise RuntimeError, "error at Blackboex.DynamicApi.Api_abc123_def456.handle/1"
        end
        """
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/exception-api", Jason.encode!(%{}))

      assert conn.status == 500
      response = json_response(conn, 500)
      assert response["error"] in ["handler error", "API execution failed"]

      # Detail must not contain raw internal module paths
      detail = response["detail"] || ""
      refute detail =~ "Blackboex.DynamicApi.Api_"
      refute detail =~ "Elixir.Blackboex"
    end

    test "500 response includes a detail field", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user, %{
        name: "Error Detail API",
        slug: "error-detail-api",
        source_code: """
        def handle(_params) do
          raise "something went wrong"
        end
        """
      })

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/error-detail-api", Jason.encode!(%{}))

      assert conn.status == 500
      response = json_response(conn, 500)
      assert Map.has_key?(response, "error")
      assert Map.has_key?(response, "detail")
    end
  end

  # ── project env vars ──────────────────────────────────────────

  describe "project env vars" do
    setup %{org: org} do
      project = Blackboex.Projects.get_default_project(org.id)

      project_env_var_fixture(%{
        organization_id: org.id,
        project_id: project.id,
        name: "TOKEN",
        value: "super-secret-value"
      })

      :ok
    end

    defp call_api(conn, slug) do
      conn
      |> put_req_header("content-type", "application/json")
      |> post("/api/testorg/#{slug}", "{}")
    end

    test "the handler reads them with env/1", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user, %{
        source_code: ~S|def handle(_), do: %{token: env("TOKEN"), missing: env("MISSING")}|
      })

      assert json_response(call_api(conn, "calculator"), 200) ==
               %{"token" => "super-secret-value", "missing" => nil}
    end

    test "helper files read them too", %{conn: conn, org: org, user: user} do
      {api, _module} = create_and_compile_api(org, user)

      {:ok, module} =
        Compiler.compile_files(api, [
          %{path: "/src/handler.ex", content: "def handle(_), do: %{size: Token.size()}"},
          %{
            path: "/src/token.ex",
            content: ~S|defmodule Token do
              @moduledoc false
              def size, do: String.length(env("TOKEN"))
            end|
          }
        ])

      Registry.register(api.id, module)
      assert json_response(call_api(conn, "calculator"), 200) == %{"size" => 18}
    end

    test "an error never shows a value", %{conn: conn, org: org, user: user} do
      create_and_compile_api(org, user, %{
        source_code: ~S|def handle(_), do: raise("rejected " <> env("TOKEN"))|
      })

      conn = call_api(conn, "calculator")
      assert json_response(conn, 500)["detail"] == "rejected {{env.TOKEN}}"
      refute conn.resp_body =~ "super-secret-value"
    end

    test "an API does not see the variables of another project", %{conn: conn} do
      other_user = user_fixture()

      {:ok, %{organization: other_org}} =
        Blackboex.Organizations.create_organization(other_user, %{
          name: "Other Org",
          slug: "otherorg"
        })

      create_and_compile_api(other_org, other_user, %{
        source_code: ~S|def handle(_), do: %{token: env("TOKEN")}|
      })

      conn =
        conn
        |> log_in_user(other_user)
        |> put_req_header("content-type", "application/json")
        |> post("/api/otherorg/calculator", "{}")

      assert json_response(conn, 200) == %{"token" => nil}
    end
  end

  # ── 3-part path: /api/:org/:project/:api ──────────────────────

  describe "3-part path /api/:org_slug/:project_slug/:api_slug" do
    test "POST /api/org/project/api resolves and executes correctly", %{
      conn: conn,
      org: org,
      user: user
    } do
      project = Blackboex.Projects.get_default_project(org.id)
      {api, module} = create_and_compile_api(org, user)

      # Re-register with project_slug so the triple-key lookup works
      Registry.register(
        api.id,
        module
      )

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post(
          "/api/#{org.slug}/#{project.slug}/#{api.slug}",
          Jason.encode!(%{"a" => 3, "b" => 4})
        )

      assert json_response(conn, 200) == %{"result" => 7}
    end

    test "POST /api/org/invalid-project/api returns 404", %{conn: conn} do
      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/testorg/nonexistent-project/calculator", Jason.encode!(%{}))

      assert json_response(conn, 404) == %{"error" => "API not found"}
    end

    test "POST /api/org/project/invalid-api returns 404", %{conn: conn, org: org} do
      project = Blackboex.Projects.get_default_project(org.id)

      conn =
        conn
        |> put_req_header("content-type", "application/json")
        |> post("/api/#{org.slug}/#{project.slug}/nonexistent-api", Jason.encode!(%{}))

      assert json_response(conn, 404) == %{"error" => "API not found"}
    end
  end

  describe "APIs with problems" do
    test "a published API that does not compile answers 500", %{conn: conn, org: org, user: user} do
      {api, _module} = create_and_compile_api(org, user)
      {:ok, _} = Apis.update_api(api, %{status: "published", requires_auth: false})

      Apis.upsert_files(api, [
        %{path: "/src/handler.ex", content: "def handle(", file_type: "source"}
      ])

      Registry.clear()
      conn = get(conn, "/api/#{org.slug}/#{api.slug}")

      assert %{"error" => "The code of this API does not compile"} = json_response(conn, 500)
    end

    test "the short path calls the published API when a draft of another project has its name", %{
      org: org,
      user: user
    } do
      {api, _module} = create_and_compile_api(org, user)
      {:ok, _} = Apis.update_api(api, %{status: "published", requires_auth: false})

      other = project_fixture(%{user: user, org: org})
      draft = api_fixture(%{user: user, org: org, project: other, slug: api.slug})

      Apis.upsert_files(draft, [
        %{
          path: "/src/handler.ex",
          content: "def handle(_), do: %{draft: true}",
          file_type: "source"
        }
      ])

      {:ok, draft} = Apis.update_api(draft, %{status: "compiled"})

      # The member runs the draft, which loads it after the published API
      member = log_in_user(build_conn(), user)
      path = "/api/#{org.slug}/#{other.slug}/#{draft.slug}"
      assert member |> post(path) |> json_response(200) == %{"draft" => true}

      body = build_conn() |> post("/api/#{org.slug}/#{api.slug}") |> json_response(200)
      assert Map.has_key?(body, "result")
    end
  end
end

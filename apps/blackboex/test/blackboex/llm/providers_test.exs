defmodule Blackboex.LLM.ProvidersTest do
  # async: false because it changes the environment variables of the server
  use ExUnit.Case, async: false

  @moduletag :unit
  @moduletag :capture_log

  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.Providers

  @server_secret "server-secret"
  @project_key "project-key"

  # Vertex asks Google for a token first, and Codex answers through a WebSocket
  @other_transport [:google_vertex, :openai_codex]

  defp integration(provider, attrs \\ %{}) do
    # One way to sign in: with both, ReqLLM prefers the token
    secrets = [List.first(provider.any_of) || [:api_key, :access_token]] |> List.flatten()
    credentials = for name <- secrets, into: %{}, do: {Atom.to_string(name), @project_key}

    struct!(
      %Integration{
        provider: provider.id,
        model: List.first(Providers.models(provider)) || "some-model",
        base_url: if(provider.base_url_required, do: "http://llm.test/v1"),
        credentials: credentials
      },
      attrs
    )
  end

  defp provider!(id) do
    {:ok, provider} = Providers.get(id)
    provider
  end

  # Calls the client and returns the request that it sends
  defp request(integration) do
    test = self()

    plug = fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      send(test, {:request, conn, body})

      conn
      |> Plug.Conn.put_resp_content_type("application/json")
      |> Plug.Conn.send_resp(400, ~s({"error":{"message":"stop"}}))
    end

    {:ok, opts} = Providers.request_options(integration)
    http = Keyword.merge(opts[:req_http_options] || [], plug: plug, retry: false)

    # As `Blackboex.LLM.Operation` does it
    opts =
      opts
      |> Keyword.put(:model, opts[:model_spec] || opts[:model])
      |> Keyword.drop([:integration_id, :model_spec, :on_finch_request])
      |> Keyword.put(:req_http_options, http)

    {:error, _reason} =
      ReqLLM.generate_text(opts[:model], "hi", Keyword.drop(opts, [:model, :provider]))

    receive do
      {:request, conn, body} -> {conn, body}
    after
      0 -> nil
    end
  end

  defp put_server_secrets(_context) do
    names =
      Enum.flat_map(ReqLLM.Providers.list(), &List.wrap(ReqLLM.Providers.get_env_key(&1))) ++
        ~w(AWS_BEARER_TOKEN_BEDROCK AWS_SECRET_ACCESS_KEY AZURE_OPENAI_API_KEY GH_TOKEN GITHUB_TOKEN)

    names = Enum.uniq(names)
    before = Map.new(names, &{&1, System.get_env(&1)})
    Enum.each(names, &System.put_env(&1, @server_secret))

    on_exit(fn ->
      Enum.each(before, fn
        {name, nil} -> System.delete_env(name)
        {name, value} -> System.put_env(name, value)
      end)
    end)
  end

  test "an object of Claude never depends on a tool that the model must call" do
    native = [anthropic_structured_output_mode: :json_schema]

    for {provider, model, options} <- [
          {:anthropic, "claude-opus-5-6", native},
          {:amazon_bedrock, "global.anthropic.claude-opus-5-6", native},
          {:amazon_bedrock, "meta.llama-new", []},
          {:google_vertex, "claude-opus-5-6", native},
          {:google_vertex, "gemini-new", []},
          {:openrouter, "anthropic/claude-opus-5.5",
           [openrouter_structured_output_mode: :json_schema]},
          {:openrouter, "openai/gpt-new", []},
          {:openai, "gpt-new", []},
          {:deepseek, "deepseek-v4-flash", [thinking: %{type: "disabled"}]}
        ],
        do: assert(Providers.object_options(provider, model) == options)
  end

  test "lists every ReqLLM provider that generates text" do
    ids = Enum.map(Providers.list(), & &1.id)

    assert length(ids) > 50
    assert ids == Enum.uniq(ids)

    for id <- ~w(anthropic openai deepseek google groq mistral openrouter xai ollama vllm
                 lmstudio azure amazon_bedrock google_vertex) do
      assert id in ids
    end

    # Speech and rerank only
    refute "elevenlabs" in ids
    refute "cohere" in ids
    assert {:error, :unknown_provider} = Providers.get("nope")
    assert {:error, :unknown_provider} = Providers.get(nil)
  end

  describe "requests" do
    setup :put_server_secrets

    test "every provider sends the credentials of the project, never the ones of the server" do
      for provider <- Providers.list(),
          provider.key not in @other_transport,
          provider.id != "ollama" do
        assert {conn, body} = request(integration(provider)), "#{provider.id} sent no request"
        sent = inspect({conn.req_headers, conn.query_string, body}, limit: :infinity)

        assert sent =~ @project_key, "#{provider.id} did not send the project key"
        refute sent =~ @server_secret, "#{provider.id} sent a secret of the server"
      end
    end

    test "an access token replaces the key, also the one of the server" do
      for id <- ["anthropic", "openai"] do
        integration =
          integration(provider!(id), %{credentials: %{"access_token" => "project-token"}})

        {conn, _body} = request(integration)

        assert Plug.Conn.get_req_header(conn, "authorization") == ["Bearer project-token"]
        refute inspect(conn.req_headers) =~ @server_secret
      end
    end

    test "a server without a key gets a placeholder" do
      for {id, header} <- [
            {"vllm", ["Bearer not-needed"]},
            {"lmstudio", ["Bearer not-needed"]},
            {"ollama", []}
          ] do
        {conn, _body} = request(integration(provider!(id), %{credentials: %{}}))
        assert Plug.Conn.get_req_header(conn, "authorization") == header
      end
    end

    test "the base URL and a model outside the catalog reach the server" do
      {conn, body} =
        "vllm"
        |> provider!()
        |> integration(%{model: "qwen3:14b", base_url: "http://my-server:9000/v1"})
        |> request()

      assert {conn.host, conn.port, conn.request_path} ==
               {"my-server", 9000, "/v1/chat/completions"}

      assert %{"model" => "qwen3:14b"} = body = Jason.decode!(body)
      refute Map.has_key?(body, "max_tokens")
    end

    test "Bedrock signs with IAM credentials" do
      {conn, _body} =
        "amazon_bedrock"
        |> provider!()
        |> integration(%{
          credentials: %{
            "access_key_id" => "AKIDPROJECT",
            "secret_access_key" => "secret",
            "region" => "eu-west-1"
          }
        })
        |> request()

      assert [signature] = Plug.Conn.get_req_header(conn, "authorization")
      assert signature =~ "AKIDPROJECT"
      assert conn.host =~ "eu-west-1"
    end
  end

  test "Google picks the version of its API, unless the project has its own address" do
    google = provider!("google")
    assert {:ok, opts} = google |> integration() |> Providers.request_options()
    refute Keyword.has_key?(opts, :base_url)

    assert {:ok, opts} =
             google
             |> integration(%{base_url: "https://proxy.test"})
             |> Providers.request_options()

    assert opts[:base_url] == "https://proxy.test"
  end

  test "model_choices/1 tells the context and the prices" do
    choices = Map.new(Providers.model_choices(provider!("openai")))
    assert choices["gpt-4o"] == "GPT-4o · 128K context · $2.5 in / $10 out per 1M tokens"
  end

  describe "model_spec" do
    test "is absent without changes to the model" do
      {:ok, opts} = "openai" |> provider!() |> integration() |> Providers.request_options()
      refute Keyword.has_key?(opts, :model_spec)
    end

    test "changes limits and prices, also of a model outside the catalog" do
      for {model, cost} <- [{"gpt-4o", 0.00175}, {"my-fine-tuned-model", 0.0018}] do
        {:ok, opts} =
          "openai"
          |> provider!()
          |> integration(%{
            model: model,
            options: %{
              "context_window" => "9000",
              "output_limit" => "700",
              "input_price" => "1.5",
              "output_price" => "3"
            }
          })
          |> Providers.request_options()

        assert %{id: ^model, limits: %{context: 9000, output: 700}} = opts[:model_spec]
        assert %{input: 1.5, output: 3.0} = opts[:model_spec].cost
        assert Providers.max_tokens(opts[:model_spec], 5000) == 700

        # What a limit of spending counts: 1000 tokens of input, 200 of them from a cache. Only the
        # catalog knows that a cache costs less
        usage = %{input_tokens: 1_000, output_tokens: 100, cached_tokens: 200}
        assert {:ok, %{total: total}} = ReqLLM.Billing.calculate(usage, opts[:model_spec])
        assert_in_delta total, cost, 0.000001
      end
    end
  end

  test "a gateway model streams also when the catalog does not say so" do
    silent =
      for provider <- Providers.list(),
          match?({:error, _}, ReqLLM.Providers.get(provider.key)),
          model <- Enum.take(Providers.models(provider), 3),
          {:ok, known} = ReqLLM.model("#{provider.id}:#{model}"),
          get_in(known.capabilities, [:streaming, :text]) != true,
          do: integration(provider, %{model: model})

    assert silent != []

    for integration <- silent do
      {:ok, opts} = Providers.request_options(integration)
      assert get_in(opts[:model_spec].capabilities, [:streaming, :text])
    end
  end

  test "parse_headers/1 reads one header per line" do
    assert Providers.parse_headers("X-A: 1\r\n\r\nX-B:two: 2") ==
             {:ok, [{"x-a", "1"}, {"x-b", "two: 2"}]}

    for wrong <- ["no separator", "Bad Name: x", ": x", "X-A: a\0b"],
        do: assert(Providers.parse_headers(wrong) == :error)
  end

  test "a Google service account is parsed, so it is never read as a path" do
    {:ok, opts} =
      "google_vertex"
      |> provider!()
      |> integration(%{credentials: %{"service_account_json" => ~s({"client_email": "a"})}})
      |> Providers.request_options()

    assert opts[:provider_options] == [service_account_json: %{"client_email" => "a"}]
  end

  test "reads_pdf?/1 is what the catalog says" do
    assert Providers.reads_pdf?("anthropic:claude-haiku-4-5")
    refute Providers.reads_pdf?("deepseek:deepseek-v4-flash")
    refute Providers.reads_pdf?("openai:not-in-the-catalog")
  end

  test "max_tokens/2 respects the model and leaves unknown limits to the provider" do
    assert Providers.max_tokens("openai:gpt-4o", 64_000) == 16_384
    assert Providers.max_tokens("openai:gpt-4o", 100) == 100
    assert Providers.max_tokens("ollama:qwen3:14b", 64_000) == nil
    assert Providers.max_tokens("anthropic:claude-new", 64_000) == 64_000

    # Without a limit, ReqLLM asks Claude for 1,024 tokens, and the answer comes cut
    for model <- [
          "amazon_bedrock:anthropic.claude-new",
          "google_vertex:claude-new",
          "azure:claude-new"
        ],
        do: assert(Providers.max_tokens(model, 64_000) == 64_000)

    assert Providers.max_tokens("amazon_bedrock:meta.llama-new", 64_000) == nil
  end
end

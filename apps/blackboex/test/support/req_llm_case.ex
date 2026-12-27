defmodule Blackboex.ReqLLMCase do
  @moduledoc """
  Helpers to run the scenarios of the ReqLLM test suite through an LLM integration.

  The settings of each scenario go into the options of the integration, as text, the same
  way as the form sends them. The parameters are the ones of `ReqLLM.Test.Helpers`
  (Apache-2.0), because the request must be equal to the recorded one.
  """

  import ExUnit.Assertions

  alias Blackboex.LLM
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Providers
  alias Blackboex.LLM.ReqLLMClient
  alias Blackboex.ReqLLMFixtures
  alias ReqLLM.Response
  alias ReqLLM.StreamResponse

  @key "project-key"

  @deterministic [temperature: 0.0, max_tokens: 50, seed: 42]
  @creative [temperature: 0.9, max_tokens: 100, top_p: 0.8]
  @minimal [temperature: 0.5, max_tokens: 50]

  @spec key() :: String.t()
  def key, do: @key

  @spec deterministic() :: keyword()
  def deterministic, do: @deterministic

  @spec creative() :: keyword()
  def creative, do: @creative

  @spec minimal() :: keyword()
  def minimal, do: @minimal

  @doc "Creates the active integration of a project for a recording."
  @spec integrate(map(), ReqLLMFixtures.recording(), keyword()) :: map()
  def integrate(project, recording, options) do
    {:ok, provider} = Providers.get(recording.provider)

    # Azure takes some settings together with the key
    {fields, options} = Keyword.split(options, Enum.map(provider.fields, & &1.name))

    unknown = Keyword.keys(options) -- Enum.map(provider.options, & &1.name)
    assert unknown == [], "the form has no #{inspect(unknown)}"

    {:ok, integration} =
      LLM.create_integration(project, %{
        "provider" => recording.provider,
        "model" => recording.model,
        "base_url" => base_url(recording),
        "credentials" => Map.merge(credentials(recording), as_text(fields)),
        "options" => as_text(options)
      })

    {:ok, active} = LLM.activate_integration(integration)
    active
  end

  defp as_text(settings),
    do: Map.new(settings, fn {name, value} -> {to_string(name), text(value)} end)

  defp text(value) when is_binary(value) or is_atom(value) or is_number(value),
    do: to_string(value)

  defp text(value), do: Jason.encode!(value)

  defp base_url(%{provider: "azure", url: url}) do
    [prefix | _] = String.split(url.path, ["/deployments/", "/responses", "/v1/messages"])
    "https://#{url.host}#{prefix}"
  end

  defp base_url(%{provider: "amazon_bedrock", url: %{host: "bedrock-runtime-fips" <> _} = url}),
    do: "https://#{url.host}"

  defp base_url(%{provider: "vllm"}), do: "https://my-server.test/v1"
  defp base_url(_recording), do: nil

  # With a service account, Vertex would first ask Google for a token
  defp credentials(%{provider: "google_vertex", url: url}) do
    %{"access_token" => @key, "project_id" => "my-project", "region" => vertex_region(url.path)}
  end

  defp credentials(%{provider: "openai_codex"}),
    do: %{"access_token" => @key, "chatgpt_account_id" => "my-account"}

  defp credentials(%{provider: "amazon_bedrock", url: url}) do
    region = Regex.run(~r/\.([a-z]+-[a-z]+-\d)\./, url.host || "")
    %{"api_key" => @key, "region" => (region && List.last(region)) || "us-east-1"}
  end

  defp credentials(_recording), do: %{"api_key" => @key}

  defp vertex_region(path) do
    case Regex.run(~r{/locations/([^/]+)/}, path || "") do
      [_, region] -> region
      nil -> "global"
    end
  end

  @doc "Options of a call that goes through `Blackboex.LLM`, with the active integration."
  @spec app_options(map(), keyword()) :: keyword()
  def app_options(%{project: project, user: user}, replay) do
    {:ok, _client, options} = Config.client_for_project(project.id)

    with_replay(options, replay) ++
      [
        client: ReqLLMClient,
        object_client: ReqLLM.Generation,
        organization_id: project.organization_id,
        project_id: project.id,
        user_id: user.id
      ]
  end

  @doc "Model and options of a call that goes straight to ReqLLM, with the active integration."
  @spec library_options(map(), keyword()) :: {String.t() | LLMDB.Model.t(), keyword()}
  def library_options(%{project: project}, replay) do
    {:ok, _client, options} = Config.client_for_project(project.id)

    {options[:model_spec] || options[:model],
     options
     |> Keyword.drop([:model, :model_spec, :provider, :integration_id])
     |> with_replay(replay)}
  end

  # Both can have HTTP options: the headers of the integration, and the address of the replay
  defp with_replay(options, replay) do
    Keyword.merge(options, replay, fn
      :req_http_options, mine, theirs -> Keyword.merge(mine, theirs)
      _name, _mine, value -> value
    end)
  end

  @doc """
  Runs the same call twice: straight through ReqLLM, and through an integration.

  Both must send the same request. A recording can be older than the installed ReqLLM, so
  its request is not the reference: the library itself is. Returns the two results.
  """
  @spec same_request(map(), ReqLLMFixtures.recording(), keyword(), function(), function()) ::
          {term(), term()}
  def same_request(context, recording, settings, reference, ours) do
    replay = ReqLLMFixtures.replay(&ReqLLMFixtures.matching(recording, &1))
    settings = Keyword.merge(recorded_api(recording), settings)
    spec = "#{recording.provider}:#{recording.model}"

    expected = reference.(spec, reference_options(recording, settings) ++ replay)
    expected_request = last_request()

    integrate(context.project, recording, settings)
    actual = ours.(replay)
    request = last_request()

    differences = differences("request", expected_request, request)
    assert differences == [], "not the request of ReqLLM: " <> Enum.join(differences, "; ")

    # A model that the provider no longer serves has a recorded error
    cond do
      expected_request == nil or served(expected_request, recording) != 200 ->
        assert {:error, _reason} = expected

      recording.answered? ->
        assert {:ok, _response} = expected

      true ->
        :ok
    end

    {expected, actual}
  end

  @doc "Streams a text and returns the complete response."
  @spec stream(String.t() | LLMDB.Model.t(), term(), keyword()) ::
          {:ok, Response.t()} | {:error, term()}
  def stream(model, messages, options) do
    with {:ok, stream} <- ReqLLM.stream_text(model, messages, options),
         do: StreamResponse.to_response(stream)
  end

  @doc "Asserts that two calls returned the same."
  @spec assert_same_response(term(), term()) :: term()
  def assert_same_response({:ok, expected}, answer) do
    assert {:ok, response} = answer
    assert response.message.content == expected.message.content
    assert response.finish_reason == expected.finish_reason
    assert response.usage == expected.usage
    assert Response.object(response) == Response.object(expected)
    assert calls(response) == calls(expected)
  end

  def assert_same_response({:error, _error}, answer), do: assert({:error, _reason} = answer)

  # ReqLLM makes an id when the provider sends none
  defp calls(response) do
    for call <- Response.tool_calls(response),
        do: {call.function.name, call.function.arguments}
  end

  # Bedrock has two APIs, and the recordings of a model belong to one of them
  defp recorded_api(%{provider: "amazon_bedrock", url: %{host: "bedrock-runtime" <> _} = url}) do
    case ReqLLMFixtures.protocol(url.path) do
      "converse" -> [use_converse: true]
      "invoke" -> [use_converse: false]
      _compatible -> []
    end
  end

  defp recorded_api(_recording), do: []

  defp served(request, recording),
    do: ReqLLMFixtures.matching(recording, URI.parse(request.url).path).status

  # What a program that uses ReqLLM directly would write
  defp reference_options(recording, settings) do
    {key, credentials} =
      recording
      |> credentials()
      |> Enum.map(fn {name, value} -> {String.to_existing_atom(name), value} end)
      |> Keyword.split([:api_key])

    {for_provider, general} =
      Keyword.split(settings, provider_options(recording.provider))

    base_url = reference_url(recording)

    key ++
      general ++
      if(base_url, do: [base_url: base_url], else: []) ++
      case credentials ++ for_provider do
        [] -> []
        options -> [provider_options: options]
      end
  end

  # The gateways of the catalog have no module of their own, and no options
  defp provider_options(provider) do
    case provider |> String.to_existing_atom() |> ReqLLM.provider() do
      {:ok, module} -> Keyword.keys(module.provider_schema().schema)
      {:error, _reason} -> []
    end
  end

  # Without a base URL, ReqLLM streams this provider through another host than the one of its
  # other calls. An integration always uses the documented one.
  defp reference_url(%{provider: "zai_coder"}), do: "https://api.z.ai/api/coding/paas/v4"
  defp reference_url(recording), do: base_url(recording)

  defp last_request do
    receive do
      {:llm_request, request} -> request
    after
      0 -> nil
    end
  end

  defp differences(_name, same, same), do: []

  defp differences(name, %{} = expected, %{} = sent) do
    (Map.keys(expected) ++ Map.keys(sent))
    |> Enum.uniq()
    |> Enum.flat_map(&differences("#{name}.#{&1}", expected[&1], sent[&1]))
  end

  defp differences(name, expected, sent),
    do: ["#{name} is #{inspect(sent)}, expected #{inspect(expected)}"]

  @doc "Runs `fun` for each name and reports all the failures together."
  @spec for_each([String.t()], (String.t() -> term())) :: :ok
  def for_each(items, fun) do
    failures =
      for item <- items, error = failure(fn -> fun.(item) end), do: "#{item}: #{error}"

    if failures != [],
      do:
        flunk("#{length(failures)} of #{length(items)} failed\n\n" <> Enum.join(failures, "\n\n"))

    :ok
  end

  defp failure(fun) do
    fun.()
    nil
  rescue
    error -> Exception.message(error)
  after
    flush()
  end

  defp flush do
    receive do
      {:llm_request, _request} -> flush()
      {:token, _token} -> flush()
    after
      0 -> :ok
    end
  end

  # ── Parameters of the ReqLLM suite ─────────────────────────────

  @doc "Adds the reasoning settings that a model needs."
  @spec reasoning_overlay(String.t(), keyword(), pos_integer()) :: keyword()
  def reasoning_overlay(spec, options, min_tokens) do
    with {:ok, model} <- ReqLLM.model(spec),
         true <- reasoning?(model) do
      options
      |> Keyword.put_new(:reasoning_effort, :low)
      |> reasoning_constraints(model.provider, min_tokens)
    else
      _ -> options
    end
  end

  defp reasoning?(model) do
    get_in(model.capabilities || %{}, [:reasoning, :enabled]) == true or
      get_in(model.extra || %{}, [:constraints, :reasoning_effort]) in [
        :required,
        "required",
        true
      ]
  end

  defp reasoning_constraints(options, provider, min_tokens) do
    with {:ok, module} <- ReqLLM.provider(provider),
         true <- function_exported?(module, :thinking_constraints, 0),
         %{required_temperature: temperature, min_max_tokens: limit} <-
           module.thinking_constraints() do
      options |> Keyword.put(:temperature, temperature) |> at_least(max(min_tokens, limit))
    else
      _ -> at_least(options, min_tokens)
    end
  end

  defp at_least(options, tokens),
    do: Keyword.update(options, :max_tokens, tokens, &max(&1, tokens))

  @doc "Output tokens for the scenarios with tools."
  @spec tool_budget(String.t()) :: pos_integer()
  def tool_budget(spec) do
    case ReqLLM.model(spec) do
      {:ok, %{limits: %{output: output}}} when is_integer(output) and output > 0 ->
        max(64, div(output, 10))

      {:ok, %{cost: %{output: cost}}} when is_number(cost) and cost < 0.001 ->
        500

      _ ->
        150
    end
  end

  @doc "Output tokens for the usage scenario."
  @spec usage_tokens(String.t()) :: pos_integer()
  def usage_tokens(spec) do
    case ReqLLM.model(spec) do
      {:ok, model} ->
        cond do
          get_in(model.capabilities || %{}, [:reasoning, :enabled]) == true -> 500
          match?("gpt-4.1" <> _, model.model) -> 16
          get_in(model.extra || %{}, [:wire, :protocol]) == "openai_responses" -> 200
          true -> 10
        end

      _ ->
        10
    end
  end

  @spec forced_tool_choice?(String.t()) :: boolean()
  def forced_tool_choice?(spec) do
    case ReqLLM.model(spec) do
      {:ok, model} -> get_in(model.capabilities || %{}, [:tools, :forced_choice]) != false
      _ -> true
    end
  end
end

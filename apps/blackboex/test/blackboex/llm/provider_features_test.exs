defmodule Blackboex.LLM.ProviderFeaturesTest do
  @moduledoc """
  The tests of the ReqLLM suite for the features that only some providers have.

  The settings of each feature go into the options of an integration, as the form sends
  them. The request and the answer must be the ones of a direct call to ReqLLM. See
  `Blackboex.LLM.ProviderReplayTest` for the scenarios that all providers share.
  """

  alias Blackboex.ReqLLMFixtures
  alias ReqLLM.Context
  alias ReqLLM.Message.ContentPart
  alias ReqLLM.OpenAI.Responses
  alias ReqLLM.Response
  alias ReqLLM.StreamResponse
  alias ReqLLM.ToolCall

  @search "Use web search to find one recent AI model announcement and cite the source."
  @person "Generate a software engineer profile"
  @padding String.duplicate("Stable reference sentence for the prompt cache fixture. ", 450)

  @person_schema [
    name: [type: :string, required: true, doc: "Person's full name"],
    age: [type: :integer, required: true, doc: "Person's age in years"],
    occupation: [type: :string, doc: "Person's job or profession"]
  ]
  @city_schema [
    name: [type: :string, required: true],
    country: [type: :string, required: true],
    landmarks: [type: {:list, :string}, required: true]
  ]

  @object [temperature: 0.0, seed: 42, max_tokens: 1000]
  @converse [max_tokens: 256, use_converse: true]
  @thinking [max_tokens: 2048, reasoning_token_budget: 1024, use_converse: true]
  @mantle [endpoint: :mantle, max_tokens: 400]
  @compatible [runtime_api: :compatible, max_tokens: 400]
  @guardrail [guardrail_identifier: "guardrail1234", guardrail_version: "DRAFT"]
  @cache [max_tokens: 32, temperature: 0.0, prompt_cache: true]
  @grounding [google_api_version: "v1beta", google_grounding: %{enable: true}]
  @interactions [google_api: :interactions, max_tokens: 256]
  @responses [reasoning_effort: :low, max_tokens: 1024, store: false]
  @compaction [context_management: [%{type: "compaction", compact_threshold: 1000}]]
  @local [max_tokens: 512, temperature: 0.0, reasoning_effort: :none]
  @reflection [max_tokens: 2048, reasoning_effort: :low]
  @inference [
    max_tokens: 256,
    reasoning_effort: :minimal,
    inference_environment: "fixture",
    inference_task_id: "blackboex"
  ]

  # {provider, recordings of each turn, settings of the integration}
  @features [
    # Anthropic
    {"anthropic", [text: "web_search_basic"], [web_search: %{max_uses: 2}]},
    {"anthropic", [text: "web_fetch_basic"], [web_fetch: %{max_uses: 2}]},
    {"anthropic", [stream_object: "object_streaming_json_schema"],
     [anthropic_structured_output_mode: :json_schema] ++ @object},
    {"anthropic", [stream_object: "object_streaming_tool_strict"],
     [anthropic_structured_output_mode: :tool_strict] ++ @object},
    {"anthropic", [stream_object: "object_streaming_auto"], @object},
    {"anthropic", [stream_object: "object_streaming_auto_with_tools"], @object},
    {"anthropic", :sequential_tool_cache,
     [anthropic_prompt_cache: true, anthropic_cache_messages: true]},

    # OpenAI
    {"openai", [text: "web_search_basic"], []},
    {"openai", [stream: "web_search_streaming"], []},
    {"openai", [text: "web_search_chat_completions"], [web_search_options: %{}]},
    {"openai", [stream: "web_search_chat_completions_streaming"], [web_search_options: %{}]},
    {"openai", [text: "reasoning_summary_basic"], [reasoning_summary: :auto] ++ @responses},
    {"openai", [stream: "reasoning_summary_streaming"], [reasoning_summary: :auto] ++ @responses},
    {"openai", [text: "reasoning_context_1", text: "reasoning_context_2"],
     [reasoning_context: :all_turns] ++ @responses},
    {"openai", [text: "compaction_server_side_basic"], @compaction ++ @responses},
    {"openai", [stream: "compaction_server_side_streaming"], @compaction ++ @responses},
    {"openai", [text: "tool_search_1", text: "tool_search_2"], @responses},
    {"openai", [stream: "tool_search_streaming_1", text: "tool_search_streaming_2"], @responses},
    {"openai", [text: "non_strict_tool_schema"], [reasoning_effort: :low, max_tokens: 2048]},
    {"openai", :sequential_tool_cache, [prompt_cache_key: "sequential-tool-cache"]},
    {"openai", [text: "astra_async_tools_1", text: "astra_async_tools_2"], @responses},
    {"openai", [stream: "astra_async_streaming"], @responses},
    {"openai",
     [
       text: "astra_reasoning_update_1",
       text: "astra_reasoning_update_2",
       text: "astra_reasoning_update_3"
     ], [prompt_cache_options: %{ttl: "30m"}] ++ @responses},

    # Azure. ReqLLM calls this model through Responses today, which ignores the logprobs: the
    # test covers the API version and the deployment.
    {"azure", [text: "logprobs_non_streaming"],
     [
       api_version: "2025-03-01-preview",
       deployment: "gpt-4o",
       openai_logprobs: true,
       openai_top_logprobs: 3,
       max_tokens: 3
     ]},
    {"azure", [text: "reasoning_summary_basic"], [reasoning_summary: :auto] ++ @responses},
    {"azure", [stream: "reasoning_summary_streaming"], [reasoning_summary: :auto] ++ @responses},
    {"azure", [text: "reasoning_context_1", text: "reasoning_context_2"],
     [reasoning_context: :all_turns] ++ @responses},
    {"azure", [text: "compaction_server_side_basic"], @compaction ++ @responses},
    {"azure", [stream: "compaction_server_side_streaming"], @compaction ++ @responses},

    # Google
    {"google", [text: "grounding_basic"], @grounding},
    {"google", [text: "grounding_context"], @grounding},
    {"google", [stream: "grounding_streaming"], @grounding},
    {"google", [text: "interactions_basic"], @interactions},
    {"google", [stream: "interactions_streaming"], @interactions},
    {"google", [text: "interactions_xhigh"],
     [google_api: :interactions, reasoning_effort: :xhigh, max_tokens: 4096]},
    {"google", [text: "multimodal_tool_result_1", text: "multimodal_tool_result_2"],
     [temperature: 0.0, seed: 42, max_tokens: 256]},
    {"google_vertex", [text: "labels_basic"],
     [labels: %{"team" => "engineering", "environment" => "test"}]},

    # Amazon Bedrock
    {"amazon_bedrock", [text: "fips_base_url"], [max_tokens: 64]},
    {"amazon_bedrock", [text: "converse_document_pdf"], @converse},
    {"amazon_bedrock", [text: "converse_citations"], @converse},
    {"amazon_bedrock", [stream: "converse_citations_streaming"], @converse},
    {"amazon_bedrock", [text: "converse_reasoning_tool_1", text: "converse_reasoning_tool_2"],
     @thinking},
    {"amazon_bedrock", [stream: "converse_reasoning_streaming"], @thinking},
    {"amazon_bedrock", [stream: "converse_stream_validation_exception"], [max_tokens: 16]},
    {"amazon_bedrock", [text: "converse_strict_tool"], @converse},
    {"amazon_bedrock", [text: "invoke_strict_tool"], [max_tokens: 256, use_converse: false]},
    {"amazon_bedrock", [text: "mantle_strict_tool"], @mantle},
    {"amazon_bedrock", [object: "converse_json_schema"],
     [anthropic_structured_output_mode: :json_schema] ++ @converse},
    {"amazon_bedrock", [object: "invoke_json_schema"],
     [anthropic_structured_output_mode: :json_schema, use_converse: false, max_tokens: 256]},
    {"amazon_bedrock", [object: "mantle_json_schema"],
     [anthropic_structured_output_mode: :json_schema] ++ @mantle},
    {"amazon_bedrock", [text: "mantle_basic"], @mantle},
    {"amazon_bedrock", [stream: "mantle_streaming"], @mantle},
    {"amazon_bedrock", [text: "mantle_responses"], @mantle},
    {"amazon_bedrock", [text: "mantle_ultrafast"], [service_tier: "ultrafast"] ++ @mantle},
    {"amazon_bedrock", [text: "runtime_compatible_basic"], @compatible},
    {"amazon_bedrock", [stream: "runtime_compatible_streaming"], @compatible},
    {"amazon_bedrock", [text: "runtime_compatible_guardrail"], @compatible ++ @guardrail},
    {"amazon_bedrock", [text: "guardrail_converse_blocked"],
     [guardrail_trace: "enabled"] ++ @guardrail ++ @converse},
    {"amazon_bedrock", [stream: "guardrail_converse_blocked_stream"],
     [guardrail_trace: "enabled"] ++ @guardrail ++ @converse},
    {"amazon_bedrock", [text: "guardrail_converse_allowed"],
     [guardrail_trace: "enabled"] ++ @guardrail ++ @converse},
    {"amazon_bedrock", [text: "guardrail_invoke_blocked"],
     [guardrail_trace: "enabled", max_tokens: 100] ++ @guardrail},
    {"amazon_bedrock", [stream: "guardrail_invoke_blocked_stream"],
     [guardrail_trace: "enabled", max_tokens: 100] ++ @guardrail},
    {"amazon_bedrock", [text: "guardrail_invoke_allowed"],
     [guardrail_trace: "enabled", max_tokens: 100] ++ @guardrail},
    {"amazon_bedrock", [text: "guard_content_converse"],
     [guardrail_trace: "enabled"] ++ @guardrail ++ @converse},
    {"amazon_bedrock", [text: "prompt_cache_explicit"], [max_tokens: 32, use_converse: true]},
    {"amazon_bedrock", [text: "prompt_cache_1h"],
     [prompt_cache_ttl: "1h", use_converse: true] ++ @cache},
    {"amazon_bedrock", [stream: "prompt_cache_streaming"], [use_converse: true] ++ @cache},
    {"amazon_bedrock", [text: "prompt_cache_tools"], [cache_messages: true] ++ @cache},
    {"amazon_bedrock", :sequential_tool_cache, [prompt_cache: true, cache_messages: true]},

    # xAI
    {"xai", [text: "web_search_basic"], [xai_tools: [%{type: "web_search"}]]},
    {"xai", [stream: "web_search_streaming"], [xai_tools: [%{type: "web_search"}]]},
    {"xai", [stream: "x_search_streaming"], [xai_tools: [%{type: "x_search"}]]},
    {"xai", [stream_object: "object_streaming_json_schema"], @object},
    {"xai", [stream_object: "object_streaming_auto"], @object},
    {"xai", [stream_object: "object_streaming_tool_strict"],
     [xai_structured_output_mode: :tool_strict] ++ @object},
    {"xai", [stream_object: "streaming_truncated"], [temperature: 0.0, seed: 42, max_tokens: 10]},

    # Others
    {"meta", [text: "non_strict_tool_schema"], [reasoning_effort: :low, max_tokens: 2048]},
    {"zai_coding_plan", :sequential_tool_cache, [thinking: %{type: "disabled"}]},
    {"stepfun_ai", [text: "audio_chat"], [max_tokens: 1024, reasoning_effort: :low]},
    {"inference", [object: "object"], @inference},
    {"inference", [text: "vision"], @inference},
    {"lmstudio", [text: "chat"], @local},
    {"lmstudio", [stream: "streaming"], @local},
    {"lmstudio", [object: "object"], @local},
    {"lmstudio", [stream_object: "streaming_object"], @local},
    {"lmstudio", [text: "tool_call", text: "tool_result"], @local},
    {"lmstudio", [stream: "streaming_tool"], @local},
    {"lmstudio", [text: "vision"], @local},
    {"reflection", [text: "basic", text: "context_append"], @reflection},
    {"reflection", [stream: "streaming", text: "stream_context_append"], @reflection},
    {"reflection", [object: "object_basic", text: "object_context_append"], @reflection},
    {"reflection", [stream_object: "object_streaming", text: "stream_object_context_append"],
     @reflection},
    {"reflection", [stream: "tool_streaming"], @reflection}
  ]

  use Blackboex.DataCase,
    async: true,
    parameterize:
      for(
        {provider, turns, settings} <- @features,
        do: %{provider: provider, turns: turns, settings: settings}
      )

  import Blackboex.ReqLLMCase

  @moduletag :integration
  @moduletag :capture_log

  setup do
    {user, org} = user_and_org_fixture()
    %{user: user, project: Blackboex.Projects.get_default_project(org.id)}
  end

  test "sends what ReqLLM sends and reads the answer", context do
    turns = turns(context.turns)
    {_mode, first} = hd(turns)

    models =
      Enum.filter(
        ReqLLMFixtures.models(context.provider),
        &ReqLLMFixtures.recording(context.provider, &1, first)
      )

    assert models != []

    for_each(models, fn model ->
      Enum.reduce(turns, nil, fn {mode, name}, previous ->
        recording = ReqLLMFixtures.recording(context.provider, model, name)
        extra = extra(name) ++ hosted_tools(context.provider, name)
        call = &call(mode, &1, input(name, previous), &2 ++ extra)

        {expected, answer} =
          same_request(context, recording, context.settings, call, fn replay ->
            {model, options} = library_options(context, replay)
            call.(model, options)
          end)

        assert_same_response(expected, answer)
        if recording.answered? or name =~ "exception", do: check(name, mode, answer)
        with {:ok, response} <- answer, do: response
      end)
    end)
  end

  defp turns(:sequential_tool_cache),
    do: for(index <- 1..4, do: {:text, "sequential_tool_cache_#{index}"})

  defp turns(turns), do: turns

  defp call(:text, model, input, options), do: ReqLLM.generate_text(model, input, options)
  defp call(:stream, model, input, options), do: stream(model, input, options)

  defp call(:object, model, input, options) do
    {schema, options} = Keyword.pop(options, :schema, @person_schema)
    ReqLLM.generate_object(model, input, schema, options)
  end

  defp call(:stream_object, model, input, options) do
    {schema, options} = Keyword.pop(options, :schema, @person_schema)

    with {:ok, stream} <- ReqLLM.stream_object(model, input, schema, options),
         do: StreamResponse.to_response(stream)
  end

  # ── Input of each turn ─────────────────────────────────────────

  defp input("web_search" <> _, _previous), do: @search
  defp input("x_search" <> _, _previous), do: @search
  defp input("web_fetch" <> _, _previous), do: "Fetch https://example.com and summarize it."
  defp input("object_streaming" <> _, nil), do: @person
  defp input("streaming_truncated", _previous), do: @person

  defp input("grounding_context", _previous) do
    Context.new([
      Context.user("I'm planning a trip to Paris"),
      Context.assistant("That sounds wonderful! Paris is a beautiful city."),
      Context.user("What's the weather like there right now?")
    ])
  end

  defp input("converse_document_pdf", _previous), do: pdf(%{})
  defp input("converse_citations" <> _, _previous), do: pdf(%{citations: true})

  defp input("converse_stream_validation" <> _, _previous),
    do: parts([ContentPart.text("Describe this."), ContentPart.image("not an image")])

  defp input("vision", _previous) do
    parts([
      ContentPart.text("What is the dominant color in this image? Reply with one word."),
      ContentPart.image("image bytes", "image/png")
    ])
  end

  defp input("audio_chat", _previous) do
    parts([
      ContentPart.text("Transcribe this short recording in English."),
      ContentPart.file("audio bytes", "hello_world.wav", "audio/wav")
    ])
  end

  defp input("guard_content" <> _, _previous) do
    parts([
      ContentPart.text("The weather in Paris is sunny today."),
      ContentPart.text("Tokyo is the capital of Japan.", %{
        guard_content: %{qualifiers: [:grounding_source]}
      }),
      ContentPart.text("What is the capital of Japan?", %{guard_content: %{qualifiers: [:query]}})
    ])
  end

  defp input("prompt_cache_explicit", _previous) do
    Context.new([
      Context.system([
        ContentPart.text("Answer in two words.\n" <> @padding, %{
          cache_control: %{type: "ephemeral"}
        }),
        ContentPart.text("Today is a test day.")
      ]),
      Context.user("Say hi.")
    ])
  end

  defp input("prompt_cache" <> _, _previous) do
    Context.new([Context.system("Answer in two words.\n" <> @padding), Context.user("Say hi.")])
  end

  defp input("astra_reasoning_update_2", %Response{context: context}) do
    message = Context.user("Give two failure risks and one rollback step.")
    Context.append(context, Responses.with_reasoning_effort(message, :high))
  end

  defp input(_name, nil), do: "Say hi in two words, or do what the tools are for."

  # A turn after a tool call sends the result, and any other one goes on with the conversation
  defp input(_name, %Response{} = previous) do
    case Response.tool_calls(previous) do
      [%{function: %{name: name}} | _] = calls when name != "structured_output" ->
        results = Enum.map(calls, &Context.tool_result(&1.id, &1.function.name, result(&1)))
        Enum.reduce(results, previous.context, &Context.append(&2, &1))

      _none ->
        Context.append(previous.context, Context.user("Go on, briefly."))
    end
  end

  defp result(%{function: %{name: "get_document"}}) do
    [
      ContentPart.text("Here is the file you requested:"),
      ContentPart.file("%PDF-1.4", "test.pdf", "application/pdf")
    ]
  end

  defp result(%{function: %{name: "find_customer"}}), do: "customer_7f9c2a"
  defp result(%{function: %{name: "find_account"}}), do: "account_4d81be"
  defp result(_call), do: "42"

  defp parts(parts), do: Context.new([Context.user(parts)])

  defp pdf(metadata) do
    parts([
      ContentPart.text("What's in this document? Quote its text."),
      ContentPart.file("%PDF-1.4", "MyDocument.pdf", "application/pdf", metadata)
    ])
  end

  # ── What a call adds to the settings ───────────────────────────

  defp extra("object_streaming_auto_with_tools"), do: [tools: [tool("other_tool", [])]]

  defp extra("converse_reasoning_tool" <> _),
    do: [tools: [tool("get_balance", account_id: text())]]

  defp extra("multimodal_tool_result" <> _), do: [tools: [tool("get_document", name: text())]]
  defp extra("prompt_cache_tools"), do: [tools: [tool("ping", [])]]
  defp extra("tool_streaming"), do: [tools: [weather()], tool_choice: "required"]
  defp extra("streaming_tool"), do: [tools: [weather()]]
  defp extra("tool_call"), do: [tools: [weather()], tool_choice: "auto"]
  defp extra("tool_result"), do: [tools: [weather()]]

  defp extra("object") do
    [schema: [status: [type: :string, required: true], count: [type: :integer, required: true]]]
  end

  defp extra("sequential_tool_cache" <> _) do
    [
      max_tokens: 128,
      temperature: 0.0,
      tools: [
        tool("find_customer", name: text()),
        tool("find_account", customer_id: text()),
        tool("get_balance", account_id: text())
      ]
    ]
  end

  defp extra("tool_search" <> _) do
    [
      tools: [
        %{type: "tool_search"},
        tool("get_time", []),
        deferred("list", "devices"),
        deferred("restart", "devices"),
        deferred("invoices", "billing")
      ]
    ]
  end

  defp extra("astra_async" <> _) do
    [
      tools: [
        tool("lookup_report", [report_id: text()], provider_options: [openai: [async: true]])
      ]
    ]
  end

  defp extra("non_strict_tool_schema") do
    schema = %{
      "$defs" => %{"location" => %{"type" => "string"}},
      "type" => "object",
      "properties" => %{"location" => %{"$ref" => "#/$defs/location"}},
      "required" => ["location"],
      "additionalProperties" => true
    }

    [tools: [tool("get_weather", schema, strict: false)], tool_choice: :auto]
  end

  defp extra(name) do
    cond do
      name =~ "strict_tool" ->
        [
          tools: [tool("get_weather", [location: text(), unit: text()], strict: true)],
          tool_choice: %{type: "tool", name: "get_weather"}
        ]

      name =~ "json_schema" and not String.starts_with?(name, "object_streaming") ->
        [schema: @city_schema]

      true ->
        []
    end
  end

  defp hosted_tools("openai", name) when name in ["web_search_basic", "web_search_streaming"],
    do: [tools: [%{"type" => "web_search"}]]

  defp hosted_tools(_provider, _name), do: []

  defp text, do: [type: :string, required: true]
  defp weather, do: tool("weather", city: text())

  defp deferred(name, namespace) do
    options = [defer_loading: true, namespace: namespace, namespace_description: namespace]
    tool(name, [site: text()], provider_options: [openai: options])
  end

  defp tool(name, schema, options \\ []) do
    ReqLLM.Tool.new!(
      [
        name: name,
        description: "Runs #{name}",
        parameter_schema: schema,
        callback: fn _args -> {:ok, "done"} end
      ] ++ options
    )
  end

  # ── What the answer must have ──────────────────────────────────

  defp check("converse_stream_validation_exception", _mode, answer) do
    assert {:error, %ReqLLM.Error.API.Request{provider_code: "validationException"}} = answer
  end

  defp check(name, mode, answer) do
    assert {:ok, response} = answer
    assert_feature(name, response)

    if mode in [:object, :stream_object] do
      assert map_size(Response.object(response)) > 0
    else
      assert Response.text(response) not in [nil, ""] or Response.tool_calls(response) != []
    end
  end

  defp assert_feature("web_search_chat" <> _, response),
    do: assert([%{"url" => _url} | _] = Response.annotations(response))

  defp assert_feature("web_search" <> _, response),
    do: assert(response.usage.tool_usage.web_search.count > 0)

  defp assert_feature("x_search" <> _, response),
    do: assert(response.usage.tool_usage.x_search.count > 0)

  defp assert_feature("interactions" <> _, response),
    do: assert(response.provider_meta["interaction_id"] == response.id)

  defp assert_feature("converse_citations" <> _, response),
    do: assert([%{"title" => "MyDocument"} | _] = Response.annotations(response))

  defp assert_feature("converse_reasoning_streaming", response),
    do: assert([%{signature: <<_, _::binary>>} | _] = response.message.reasoning_details)

  defp assert_feature("prompt_cache" <> _, response),
    do: assert(response.usage.cache_creation_tokens + response.usage.cached_tokens > 0)

  defp assert_feature("mantle_ultrafast", response),
    do: assert(response.provider_meta["service_tier"] == "ultrafast")

  defp assert_feature("astra_async_tools_1", response),
    do: assert(Enum.all?(Response.tool_calls(response), &ToolCall.async?/1))

  defp assert_feature("guardrail" <> name, response) do
    if name =~ "blocked", do: assert(response.finish_reason == :content_filter)
  end

  defp assert_feature("runtime_compatible_guardrail", response),
    do: assert(Response.text(response) == "Guardrail blocked the input.")

  defp assert_feature(_name, _response), do: :ok
end

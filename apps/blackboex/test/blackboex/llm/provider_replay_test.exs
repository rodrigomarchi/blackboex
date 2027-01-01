defmodule Blackboex.LLM.ProviderReplayTest do
  @moduledoc """
  The scenarios of the ReqLLM test suite, for every provider and model that it recorded.

  Each one runs twice: straight through ReqLLM, and through an integration that is created
  as the form does it. The requests and the answers must be the same. A local server sends
  the recorded bytes, so no test here needs a key or the network.
  """

  alias Blackboex.LLM
  alias Blackboex.LLM.StoredMessage
  alias Blackboex.ReqLLMFixtures
  alias ReqLLM.Context
  alias ReqLLM.Response
  alias ReqLLM.StreamResponse

  # The first recording of each scenario
  @scenarios [
    basic: "basic",
    streaming: "streaming",
    usage: "usage",
    token_limit: "token_limit",
    context_append: "context_append_1",
    multi_tool: "multi_tool",
    no_tool: "no_tool",
    tool_round_trip: "tool_round_trip_1",
    object_basic: "object_basic",
    object_streaming: "object_streaming",
    reasoning: "reasoning_basic"
  ]

  # One parameter set for each provider and scenario: ExUnit runs them at the same time
  use Blackboex.DataCase,
    async: true,
    parameterize:
      for(
        provider <- ReqLLMFixtures.providers(),
        {scenario, first} <- @scenarios,
        models =
          Enum.filter(
            ReqLLMFixtures.models(provider),
            &ReqLLMFixtures.recording(provider, &1, first)
          ),
        models != [],
        do: %{provider: provider, scenario: scenario, models: models}
      )

  import Blackboex.ReqLLMCase

  @moduletag :integration
  @moduletag :capture_log
  @moduletag timeout: 300_000

  @person [
    name: [type: :string, required: true, doc: "Person's full name"],
    age: [type: :pos_integer, required: true, doc: "Person's age in years"],
    occupation: [type: :string, doc: "Person's job or profession"]
  ]

  setup do
    {user, org} = user_and_org_fixture()
    %{user: user, project: Blackboex.Projects.get_default_project(org.id)}
  end

  test "sends what ReqLLM sends and reads the answer", context do
    for_each(context.models, &scenario(context.scenario, context.provider, &1, context))
  end

  # ── Scenarios ──────────────────────────────────────────────────

  defp scenario(:basic, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "basic")
    settings = reasoning_overlay(spec(recording), deterministic(), 2000)
    text(context, recording, "Hello world!", settings)
  end

  defp scenario(:usage, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "usage")
    settings = Keyword.put(deterministic(), :max_tokens, usage_tokens(spec(recording)))
    text(context, recording, "Hi there!", settings)
  end

  defp scenario(:token_limit, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "token_limit")
    settings = reasoning_overlay(spec(recording), Keyword.put(minimal(), :max_tokens, 100), 3000)
    text(context, recording, "Write a very long story about dragons and adventures", settings)
  end

  defp scenario(:streaming, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "streaming")
    system = "You are a helpful, creative assistant."
    prompt = "Say hello in one short, imaginative sentence."
    messages = Context.new([Context.system(system), Context.user(prompt)])
    test = self()

    {expected, answer} =
      same_request(
        context,
        recording,
        reasoning_overlay(spec(recording), creative(), 2000),
        &stream(&1, messages, &2),
        fn replay ->
          options = [system: system, token_callback: &send(test, {:token, &1})]
          LLM.stream_text(prompt, app_options(context, replay) ++ options)
        end
      )

    assert_answer(expected, answer)
    if match?({:ok, %{content: <<_, _::binary>>}}, answer), do: assert_received({:token, _token})
  end

  defp scenario(:context_append, provider, model, context) do
    settings = Keyword.put(deterministic(), :max_tokens, 1024)
    messages = Context.new([Context.user("Respond with a single word 'Hi'.")])

    first = ReqLLMFixtures.recording(provider, model, "context_append_1")
    {:ok, response} = generate(context, first, settings, messages)

    second = ReqLLMFixtures.recording(provider, model, "context_append_2")
    messages = Context.append(response.context, Context.user("Hi again"))
    {:ok, response} = generate(context, second, settings, messages)

    assert Response.text(response) not in [nil, ""] or Response.reasoning_tokens(response) > 0
    assert length(response.context.messages) >= 4
  end

  defp scenario(:multi_tool, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "multi_tool")

    tools = [
      tool("get_weather", "Get current weather information for a location",
        location: [type: :string, required: true],
        unit: [type: {:in, ["celsius", "fahrenheit"]}]
      ),
      tool("tell_joke", "Tell a funny joke", topic: [type: :string, doc: "Topic for the joke"]),
      tool("get_time", "Get the current time", [])
    ]

    prompt = "What's the weather like in Paris, France?"

    with {:ok, response} <-
           generate(context, recording, tool_settings(recording), prompt, tools: tools) do
      if recording.answered?,
        do: assert(Response.tool_calls(response) != [] or response.finish_reason == :length)
    end
  end

  defp scenario(:no_tool, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "no_tool")

    tools = [
      tool("get_weather", "Get current weather information for a location",
        location: [type: :string, required: true]
      )
    ]

    prompt = "Tell me a joke about cats"

    with {:ok, response} <-
           generate(context, recording, tool_settings(recording), prompt, tools: tools),
         do: assert(response.message.role == :assistant)
  end

  defp scenario(:tool_round_trip, provider, model, context) do
    first = ReqLLMFixtures.recording(provider, model, "tool_round_trip_1")
    second = ReqLLMFixtures.recording(provider, model, "tool_round_trip_2")
    settings = Keyword.put(deterministic(), :max_tokens, tool_budget(spec(first)))

    tools = [
      ReqLLM.tool(
        name: "add",
        description: "Add two integers",
        parameter_schema: [
          a: [type: :integer, required: true],
          b: [type: :integer, required: true]
        ],
        callback: fn %{a: a, b: b} -> {:ok, a + b} end
      )
    ]

    choice =
      cond do
        provider == "meta" -> :auto
        forced_tool_choice?(spec(first)) -> %{type: "tool", name: "add"}
        true -> "required"
      end

    prompt =
      "Use the add tool to compute 2 + 3. After the tool result arrives, respond with 'sum=<value>'."

    with {:ok, response} <-
           generate(context, first, settings, prompt, tools: tools, tool_choice: choice),
         [_ | _] = calls when second != nil <- Response.tool_calls(response) do
      messages = Context.execute_and_append_tools(response.context, calls, tools)

      with {:ok, response} <- generate(context, second, settings, messages),
           do: assert(Response.text(response) not in [nil, ""])

      continue_later(context, second, settings, messages, tools)
    end
  end

  defp scenario(:object_basic, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "object_basic")
    prompt = "Generate a software engineer profile"

    {expected, answer} =
      same_request(
        context,
        recording,
        object_settings(recording),
        fn model, options ->
          ReqLLM.generate_object(model, prompt, @person, with_mode(options, provider))
        end,
        &LLM.generate_object(prompt, @person, app_options(context, &1))
      )

    case expected do
      {:ok, %{finish_reason: :length}} ->
        assert answer == {:error, :answer_too_long}

      {:ok, response} ->
        assert {:ok, %{object: object}} = answer
        assert object == Response.object(response)
        if recording.answered?, do: assert_object(object, response)

      {:error, _error} ->
        assert {:error, _reason} = answer
    end
  end

  defp scenario(:object_streaming, provider, model, context) do
    recording = ReqLLMFixtures.recording(provider, model, "object_streaming")

    call = fn model, options ->
      with {:ok, stream} <-
             ReqLLM.stream_object(model, "Generate a software engineer profile", @person, options),
           do: StreamResponse.to_response(stream)
    end

    {expected, answer} =
      same_request(context, recording, object_settings(recording), call, fn replay ->
        {model, options} = library_options(context, replay)
        call.(model, options)
      end)

    case expected do
      {:ok, response} ->
        assert {:ok, answer} = answer
        assert Response.object(answer) == Response.object(response)
        if recording.answered?, do: assert_object(Response.object(answer), response)

      {:error, _error} ->
        assert {:error, _reason} = answer
    end
  end

  defp scenario(:reasoning, provider, model, context) do
    settings = [max_tokens: 5000, temperature: 1.0, reasoning_effort: :low]
    recording = ReqLLMFixtures.recording(provider, model, "reasoning_basic")
    prompt = "Solve 12*7 and show your internal thinking (brief)."

    with {:ok, response} <- generate(context, recording, [seed: 42] ++ settings, prompt),
         do: assert_thought(response)

    if recording = ReqLLMFixtures.recording(provider, model, "reasoning_streaming") do
      messages =
        Context.new([
          Context.system("You are a careful, step-by-step reasoner."),
          Context.user("Briefly think through your approach, then answer: What is 15*3?")
        ])

      {expected, answer} =
        same_request(
          context,
          recording,
          [top_p: 0.8] ++ settings,
          &stream(&1, messages, &2),
          fn replay ->
            {model, options} = library_options(context, replay)
            stream(model, messages, options)
          end
        )

      assert_same_response(expected, answer)
      with {:ok, response} when recording.answered? <- answer, do: assert_thought(response)
    end
  end

  # An AI node keeps the messages in the database and continues the conversation days later
  defp continue_later(context, recording, settings, messages, tools) do
    stored =
      for message <- messages do
        {:ok, binary} = StoredMessage.dump(message)
        {:ok, message} = StoredMessage.load(binary)
        message
      end

    {expected, answer} =
      same_request(
        context,
        recording,
        settings,
        &ReqLLM.generate_text(&1, Context.new(Enum.to_list(messages)), &2 ++ [tools: tools]),
        &LLM.generate_text(stored, app_options(context, &1) ++ [tools: tools])
      )

    assert_answer(expected, answer)
  end

  # ── Calls ──────────────────────────────────────────────────────

  defp spec(recording), do: "#{recording.provider}:#{recording.model}"

  defp tool_settings(recording) do
    budget = tool_budget(spec(recording))

    reasoning_overlay(
      spec(recording),
      Keyword.put(deterministic(), :max_tokens, budget),
      budget * 2
    )
  end

  defp object_settings(recording),
    do: reasoning_overlay(spec(recording), Keyword.put(deterministic(), :max_tokens, 500), 500)

  # Blackboex always asks Anthropic for its strict mode
  defp with_mode(options, "anthropic"),
    do: options ++ [anthropic_structured_output_mode: :tool_strict]

  defp with_mode(options, _provider), do: options

  defp tool(name, description, schema) do
    ReqLLM.tool(
      name: name,
      description: description,
      parameter_schema: schema,
      callback: fn _args -> {:ok, "done"} end
    )
  end

  defp text(context, recording, prompt, settings) do
    {expected, answer} =
      same_request(
        context,
        recording,
        settings,
        &ReqLLM.generate_text(&1, prompt, &2),
        &LLM.generate_text(prompt, app_options(context, &1))
      )

    assert_answer(expected, answer)
  end

  defp generate(context, recording, settings, prompt, extra \\ []) do
    {expected, answer} =
      same_request(
        context,
        recording,
        settings,
        &ReqLLM.generate_text(&1, prompt, &2 ++ extra),
        fn replay ->
          {model, options} = library_options(context, replay)
          ReqLLM.generate_text(model, prompt, options ++ extra)
        end
      )

    assert_same_response(expected, answer)
    answer
  end

  # ── Assertions ─────────────────────────────────────────────────

  # A text without its end is not an answer
  defp assert_answer({:ok, %{finish_reason: :length}}, answer),
    do: assert(answer == {:error, :answer_too_long})

  defp assert_answer({:ok, response}, answer) do
    assert {:ok, answer} = answer
    assert answer.content == (Response.text(response) || "")
    assert answer.input_tokens == (response.usage[:input_tokens] || 0)
    assert answer.output_tokens == (response.usage[:output_tokens] || 0)
  end

  defp assert_answer({:error, _error}, answer), do: assert({:error, _reason} = answer)

  # Without an object, the recorded answer reached the limit of tokens before it
  defp assert_object(object, response) do
    assert (is_map(object) and object != %{}) or response.usage[:output_tokens] > 0,
           "unexpected object: #{inspect(object)}"
  end

  defp assert_thought(response) do
    output = (Response.text(response) || "") <> (Response.thinking(response) || "")
    assert output != "" or Response.reasoning_tokens(response) > 0
    assert response.message.role == :assistant

    for detail <- response.message.reasoning_details || [] do
      assert %ReqLLM.Message.ReasoningDetails{} = detail
    end
  end
end

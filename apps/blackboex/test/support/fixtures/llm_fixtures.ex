defmodule Blackboex.LlmFixtures do
  @moduledoc """
  Test helpers for creating LLM usage entities.
  """

  alias Blackboex.LLM.Usage, as: LlmUsage
  alias Blackboex.Repo
  alias ReqLLM.Context
  alias ReqLLM.StreamChunk
  alias ReqLLM.StreamResponse
  alias ReqLLM.StreamResponse.MetadataHandle
  alias ReqLLM.ToolCall

  @doc """
  Inserts an LLM usage row.

  ## Required

    * `:project_id` - the project ID

  ## Optional

    * `:organization_id` - the organization ID
    * `:provider` - LLM provider (default: "openai")
    * `:model` - model name (default: "gpt-4o-mini")
    * `:operation` - operation type (default: "chat")
    * `:input_tokens` - input tokens (default: 100)
    * `:output_tokens` - output tokens (default: 50)
    * `:cost_micros` - cost in millionths of a dollar (default: 1_000)
    * `:flow_id`, `:interface_id` - what asked for the call
    * `:duration_ms` - duration (default: 100)
    * `:inserted_at` - timestamp override (set after insert if provided)

  Returns the LLM usage struct.
  """
  @spec llm_usage_fixture(map()) :: LlmUsage.t()
  def llm_usage_fixture(attrs \\ %{}) do
    {inserted_at, attrs} = Map.pop(attrs, :inserted_at)

    user_id =
      Map.get_lazy(attrs, :user_id, fn ->
        Blackboex.AccountsFixtures.user_fixture().id
      end)

    attrs = Map.put(attrs, :user_id, user_id)

    usage =
      %LlmUsage{}
      |> LlmUsage.changeset(
        Map.merge(
          %{
            provider: "openai",
            model: "gpt-4o-mini",
            operation: "chat",
            input_tokens: 100,
            output_tokens: 50,
            cost_micros: 1_000,
            duration_ms: 100
          },
          attrs
        )
      )
      |> Repo.insert!()

    case inserted_at do
      nil ->
        usage

      %DateTime{} = dt ->
        usage
        |> Ecto.Changeset.change(%{inserted_at: dt})
        |> Repo.update!()
    end
  end

  @doc "Valid attributes of an LLM usage, for `:user` and `:org`."
  @spec usage_attrs(map()) :: map()
  def usage_attrs(%{user: user, org: org}) do
    %{
      user_id: user.id,
      organization_id: org.id,
      project_id: Blackboex.Projects.get_default_project(org.id).id,
      provider: "anthropic",
      model: "anthropic:claude-sonnet-5-6",
      input_tokens: 100,
      output_tokens: 200,
      cost_micros: 5,
      operation: "code_generation",
      duration_ms: 1500
    }
  end

  @doc """
  Answers the calls that ask for an object, with `fun.(model, messages, schema, options)`. It is the
  same for all the processes, so the test cannot be `async`.
  """
  @spec stub_objects(function()) :: :ok
  def stub_objects(fun) when is_function(fun, 4) do
    Application.put_env(:blackboex, :llm_object_client, fun)
    ExUnit.Callbacks.on_exit(fn -> Application.delete_env(:blackboex, :llm_object_client) end)
  end

  @doc """
  The answer of a model that calls tools. Each call is `{name, arguments}`. `text` is what it
  says together with them.
  """
  @spec tool_calls_fixture([{String.t(), map() | String.t()}], String.t()) :: map()
  def tool_calls_fixture(calls, text \\ "") do
    calls =
      for {name, arguments} <- calls do
        json = if is_binary(arguments), do: arguments, else: Jason.encode!(arguments)
        ToolCall.new("call_#{System.unique_integer([:positive])}", name, json)
      end

    %{
      content: text,
      finish_reason: :tool_calls,
      message: Context.assistant(text, tool_calls: calls),
      usage: %{input_tokens: 10, output_tokens: 5}
    }
  end

  @doc """
  What the AI answers when it builds a flow: `flow` is the answer with the flow, and the other call
  gets one example, where that flow gives something for `input`. It takes the options of the call.
  """
  @spec flow_or_examples(keyword(), String.t(), map()) :: String.t()
  def flow_or_examples(call_options, flow, input \\ %{}) do
    if call_options[:system] =~ "You write examples",
      do: Jason.encode!(%{examples: [%{name: "one", input: input, expected: "*"}]}),
      else: flow
  end

  @doc "The answer of a provider that streams `text` in one piece."
  @spec stream_response_fixture(String.t() | [String.t()], map()) :: StreamResponse.t()
  def stream_response_fixture(text, usage) do
    {:ok, metadata_handle} =
      MetadataHandle.start_link(fn -> %{usage: usage} end)

    %StreamResponse{
      stream: text |> List.wrap() |> Enum.map(&StreamChunk.text/1),
      metadata_handle: metadata_handle,
      cancel: fn -> :ok end,
      model: LLMDB.Model.new!(%{id: "local", provider: :openai}),
      context: ReqLLM.Context.new([])
    }
  end
end

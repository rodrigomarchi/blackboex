defmodule Blackboex.LLM.Operation do
  @moduledoc """
  Guarded execution path for LLM operations.

  This module owns the common operational guardrails around provider calls:
  the limits of spending, circuit breaker checks/recording, usage persistence, cost
  extraction, and stable metadata normalization.

  It is also the only place that repeats a call. It waits for a provider that is busy or down, and
  never asks again after a timeout, or after a person saw part of the answer: the provider can
  charge for both. An answer without its end is an error (`Blackboex.LLM.Failure`).

  Each call has its record of usage before it starts, so a call that a crash stops is not lost.
  """

  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.ClientBehaviour
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.Cost
  alias Blackboex.LLM.Failure
  alias Blackboex.LLM.Providers
  alias Blackboex.LLM.Spending
  alias Blackboex.LLM.Usage
  alias Blackboex.Repo
  alias Blackboex.Telemetry.Events

  require Logger

  # A model that thinks can say nothing for some minutes
  @timeout_ms 180_000
  # With the time doubling, they wait for half a minute in total
  @retries 5
  @longest_wait_s 30
  @interrupted "interrupted"
  # With what the model thinks. Without it ReqLLM asks some providers for only 4,096
  @object_tokens 16_000
  # It arrives whole, and not in pieces as a text
  @object_timeout_ms 600_000

  @type operation_result :: %{
          optional(:content) => String.t(),
          optional(:finish_reason) => atom() | nil,
          optional(:message) => ReqLLM.Message.t(),
          optional(:object) => map() | nil,
          required(:usage) => map(),
          required(:usage_id) => Ecto.UUID.t(),
          required(:input_tokens) => non_neg_integer(),
          required(:output_tokens) => non_neg_integer(),
          required(:cost_micros) => non_neg_integer()
        }

  @type embed_result :: %{
          required(:vectors) => [[number()]],
          required(:usage) => map(),
          required(:usage_id) => Ecto.UUID.t(),
          required(:input_tokens) => non_neg_integer(),
          required(:output_tokens) => non_neg_integer(),
          required(:cost_micros) => non_neg_integer()
        }

  @type metadata :: %{
          required(:api_id) => Ecto.UUID.t() | nil,
          required(:flow_id) => Ecto.UUID.t() | nil,
          required(:interface_id) => Ecto.UUID.t() | nil,
          required(:integration_id) => Ecto.UUID.t() | nil,
          required(:model) => String.t(),
          required(:model_spec) => String.t() | LLMDB.Model.t(),
          required(:on_usage) => (map() -> term()) | nil,
          required(:operation) => String.t(),
          required(:organization_id) => Ecto.UUID.t(),
          required(:project_id) => Ecto.UUID.t(),
          required(:provider) => atom(),
          required(:user_id) => integer() | nil
        }

  @missing %{
    project_id: :missing_project_id,
    organization_id: :missing_organization_id,
    model: :missing_model,
    provider: :missing_provider
  }

  @internal_opts [
    :api_id,
    :client,
    :flow_id,
    :integration_id,
    :interface_id,
    :model,
    :model_spec,
    :object_client,
    :on_usage,
    :operation,
    :organization_id,
    :project_id,
    :provider,
    :structured_client,
    :stream_client,
    :token_callback,
    :user_id
  ]

  @doc """
  Asks for the meaning of texts, with the integration and the model of the options. The active
  integration of the project has nothing to do with it: only vectors of one model can be compared.
  """
  @spec embed([String.t()], keyword()) :: {:ok, embed_result()} | {:error, term()}
  def embed(texts, opts) do
    with {:ok, meta, client, llm_opts} <- resolve_embedding(opts),
         :ok <- allow(meta) do
      provider_opts =
        llm_opts
        |> Keyword.drop(@internal_opts)
        |> Keyword.put(:model, request_model(llm_opts, meta))

      meta
      |> execute(provider_opts, &client.embed(texts, &1))
      |> format_embed_result()
    end
  end

  defp format_embed_result({:ok, %{vectors: vectors}, usage_row, usage_attrs}),
    do: {:ok, usage_row |> usage_result(usage_attrs) |> Map.put(:vectors, vectors)}

  defp format_embed_result({:error, reason}), do: {:error, reason}

  defp resolve_embedding(opts) do
    with {:ok, project_id} <- required_opt(opts, :project_id),
         {:ok, client, llm_opts} <-
           Config.client_for_embedding(project_id, opts[:integration_id], opts[:model]) do
      {:ok, metadata(opts, llm_opts), client, llm_opts}
    end
  end

  @doc """
  Asks for a text. It always arrives in pieces, so a long answer has no limit of time.

  With a list of messages it continues a conversation. With `:tools`, the `:message` of the
  result can have calls to them. Nothing here runs a tool.

  - `:token_callback` gets each piece of the text, in the process that calls this
  - `:on_usage` gets the tokens and the cost of the call, also when it fails
  """
  @spec stream_text(ClientBehaviour.prompt(), keyword()) ::
          {:ok, operation_result()} | {:error, term()}
  def stream_text(prompt, opts \\ [])
      when (is_binary(prompt) or is_list(prompt)) and is_list(opts) do
    with {:ok, client, llm_opts, meta} <- resolve(opts),
         :ok <- allow(meta) do
      provider_opts =
        llm_opts
        |> build_provider_opts(opts, meta)
        |> Keyword.put(:model, request_model(llm_opts, meta))

      shown = :counters.new(1, [])
      callback = counted(opts[:token_callback], shown)
      client = stream_client(opts, client)

      meta
      |> execute(
        stream_opts(provider_opts),
        &call_stream_client(client, prompt, &1, callback),
        fn -> :counters.get(shown, 1) == 0 end
      )
      |> format_text_result()
    end
  end

  @doc """
  Asks for an object with the fields of `schema`.
  """
  @spec generate_object(ReqLLM.Context.prompt(), keyword() | map() | Zoi.Type.t(), keyword()) ::
          {:ok, operation_result()} | {:error, term()}
  def generate_object(messages, schema, opts \\ []) when is_list(opts) do
    with {:ok, _client, llm_opts, meta} <- resolve(opts),
         :ok <- allow(meta) do
      opts =
        Keyword.merge([max_tokens: @object_tokens, receive_timeout: @object_timeout_ms], opts)

      provider_opts =
        llm_opts
        |> build_provider_opts(opts, meta)
        # That option is only for streaming: Req refuses it in the other calls
        |> Keyword.delete(:on_finch_request)
        |> add_provider_options(Providers.object_options(meta.provider, meta.model))

      client = object_client(opts)
      model = request_model(llm_opts, meta)

      meta
      |> execute(provider_opts, &call_object_client(client, model, messages, schema, &1))
      |> format_object_result()
    end
  end

  @spec resolve(keyword()) :: {:ok, module(), keyword(), metadata()} | {:error, term()}
  defp resolve(opts) do
    with {:ok, project_id} <- required_opt(opts, :project_id),
         {:ok, _organization_id} <- required_opt(opts, :organization_id),
         {:ok, client, llm_opts} <- Config.resolve_client(opts),
         {:ok, model} <-
           required_opt(Keyword.merge(llm_opts, Keyword.take(opts, [:model])), :model),
         {:ok, provider} <-
           required_opt(Keyword.merge(llm_opts, Keyword.take(opts, [:provider])), :provider) do
      {:ok, client, llm_opts,
       metadata([project_id: project_id] ++ opts,
         model: model,
         model_spec: llm_opts[:model_spec],
         provider: provider,
         integration_id: llm_opts[:integration_id]
       )}
    end
  end

  defp metadata(opts, llm_opts) do
    %{
      api_id: opts[:api_id],
      flow_id: opts[:flow_id],
      interface_id: opts[:interface_id],
      integration_id: llm_opts[:integration_id],
      model: llm_opts[:model],
      model_spec: llm_opts[:model_spec] || llm_opts[:model],
      on_usage: opts[:on_usage],
      operation: opts[:operation] || "llm_operation",
      organization_id: opts[:organization_id],
      project_id: opts[:project_id],
      provider: llm_opts[:provider],
      user_id: opts[:user_id]
    }
  end

  @spec required_opt(keyword(), atom()) :: {:ok, term()} | {:error, atom()}
  defp required_opt(opts, key) do
    case Keyword.get(opts, key) do
      value when value in [nil, ""] -> {:error, Map.fetch!(@missing, key)}
      value -> {:ok, value}
    end
  end

  @spec record_usage(map()) :: {:ok, Usage.t()} | {:error, Ecto.Changeset.t()}
  def record_usage(attrs), do: %Usage{} |> Usage.changeset(attrs) |> Repo.insert()

  # A call that the limit refuses is not a failure of the provider
  @spec allow(metadata()) :: :ok | {:error, :llm_circuit_open | Exception.t()}
  defp allow(meta) do
    with :ok <- Spending.check(meta) do
      if CircuitBreaker.allow?(circuit(meta)), do: :ok, else: {:error, :llm_circuit_open}
    end
  end

  # Each integration has its own key and address, so its failures say nothing about the others
  @spec circuit(metadata()) :: {Ecto.UUID.t(), Ecto.UUID.t() | atom()}
  defp circuit(meta), do: {meta.project_id, meta.integration_id || meta.provider}

  # The spec brings the limits and prices that the integration sets
  @spec request_model(keyword(), metadata()) :: String.t() | LLMDB.Model.t()
  defp request_model(llm_opts, meta), do: llm_opts[:model_spec] || meta.model

  @spec build_provider_opts(keyword(), keyword(), metadata()) :: keyword()
  defp build_provider_opts(llm_opts, opts, meta) do
    # The settings of the integration win over the defaults of each AI feature
    opts
    |> Keyword.drop(@internal_opts)
    |> limit_tokens(request_model(llm_opts, meta))
    |> Keyword.merge(Keyword.drop(llm_opts, @internal_opts))
  end

  @spec limit_tokens(keyword(), String.t() | LLMDB.Model.t()) :: keyword()
  defp limit_tokens(opts, model) do
    with wanted when is_integer(wanted) <- opts[:max_tokens],
         limit when is_integer(limit) <- Providers.max_tokens(model, wanted) do
      Keyword.put(opts, :max_tokens, limit)
    else
      nil -> Keyword.delete(opts, :max_tokens)
    end
  end

  @spec add_provider_options(keyword(), keyword()) :: keyword()
  defp add_provider_options(opts, []), do: opts

  defp add_provider_options(opts, extra),
    do: Keyword.update(opts, :provider_options, extra, &Keyword.merge(extra, &1))

  # ── Call ─────────────────────────────────────────────────────

  @typep call :: (keyword() -> {:ok, term()} | {:error, term()})

  @spec execute(metadata(), keyword(), call(), (-> boolean())) ::
          {:ok, term(), Usage.t(), map()} | {:error, term()}
  defp execute(meta, options, call, unseen? \\ fn -> true end) do
    {retries, options} = Keyword.pop(options, :max_retries, @retries)

    options =
      options |> Keyword.put_new(:receive_timeout, @timeout_ms) |> Keyword.put(:max_retries, 0)

    case start_usage(meta) do
      {:ok, usage_row} ->
        {duration_ms, result} =
          timed(fn -> attempt(call, options, unseen?, retries, 1) end)

        finish(result, meta, usage_row, duration_ms)

      {:error, changeset} ->
        {:error, {:usage_persistence_failed, changeset}}
    end
  end

  defp attempt(call, options, unseen?, retries, seconds) do
    with {:error, reason, failure, nil} = error <- ask(call, options) do
      wait = Failure.retry_after(reason) || seconds

      if retries > 0 and Failure.repeat?(failure) and wait <= @longest_wait_s and unseen?.() do
        Process.sleep(wait * Application.get_env(:blackboex, :llm_retry_second_ms, 1_000))
        attempt(call, options, unseen?, retries - 1, seconds * 2)
      else
        error
      end
    end
  end

  # An answer without its end also has a cost
  defp ask(call, options) do
    with {:ok, response} <- call.(options),
         {:ended, :ok, _response} <-
           {:ended, response |> from_response(:finish_reason) |> ended(response), response} do
      {:ok, response}
    else
      {:ended, failure, response} -> {:error, failure, failure, response}
      {:error, reason} -> {:error, reason, Failure.from(reason), nil}
    end
  rescue
    error -> {:error, error, Failure.from(error), nil}
  catch
    :exit, reason -> {:error, reason, Failure.from(reason), nil}
  end

  defp ended(:length, _response), do: :answer_too_long
  defp ended(:content_filter, _response), do: :answer_filtered
  defp ended(:cancelled, _response), do: :answer_incomplete

  # ReqLLM says `:error` for each reason that it does not know, as the "tool_call" of DeepSeek
  # in Azure. An answer with a call to a tool is whole
  defp ended(:error, %{message: %{tool_calls: [_ | _]}}), do: :ok
  defp ended(:error, _response), do: :answer_incomplete

  # ReqLLM loses the reason that the OpenAI models of Bedrock send in the last piece. That piece
  # is also the only one with the tokens
  defp ended(:incomplete, %{model: "openai." <> _, usage: %{output_tokens: tokens}})
       when tokens > 0,
       do: :ok

  defp ended(:incomplete, _response), do: :answer_incomplete

  # Claude gave up on the schema, and what it sent can be cut. ReqLLM does not know this reason
  defp ended(:unknown, %{provider_meta: %{"stop_reason" => "schema_enforcement_failed"}}),
    do: :answer_incomplete

  defp ended(_reason, _response), do: :ok

  defp finish({:ok, response}, meta, usage_row, duration_ms) do
    CircuitBreaker.record_success(circuit(meta))
    usage_attrs = usage_attrs(meta, usage_from_response(response), duration_ms)
    {:ok, response, end_usage(meta, usage_row, usage_attrs, nil), usage_attrs}
  end

  defp finish({:error, reason, failure, response}, meta, usage_row, duration_ms) do
    Logger.warning(
      "LLM call failed: #{meta.operation}: #{Failure.name(failure)}: #{Failure.detail(reason)}"
    )

    if Failure.provider?(failure), do: CircuitBreaker.record_failure(circuit(meta))
    usage_attrs = usage_attrs(meta, usage_from_response(response), duration_ms)
    end_usage(meta, usage_row, usage_attrs, Failure.name(failure))
    {:error, failure}
  end

  defp start_usage(meta),
    do: meta |> usage_attrs(%{}, 0) |> Map.put(:error, @interrupted) |> record_usage()

  # The project can be gone when the answer arrives
  defp end_usage(meta, usage_row, attrs, error) do
    usage_row =
      usage_row
      |> Usage.changeset(Map.put(attrs, :error, error))
      |> Repo.update!(allow_stale: true)

    emit_llm_call(meta, attrs)

    if meta.on_usage,
      do: meta.on_usage.(Map.take(usage_row, [:input_tokens, :output_tokens, :cost_micros]))

    usage_row
  end

  # The silence of a stream ends the call before the connection does, or ReqLLM would ask again
  defp stream_opts(options) do
    silence = options[:stream_idle_timeout] || options[:receive_timeout] || @timeout_ms

    Keyword.merge(options,
      stream_idle_timeout: silence,
      receive_timeout: max(silence, options[:receive_timeout] || 0) + 5_000
    )
  end

  defp counted(nil, _shown), do: nil

  defp counted(callback, shown) do
    fn token ->
      :counters.add(shown, 1, 1)
      callback.(token)
    end
  end

  @spec emit_llm_call(metadata(), map()) :: :ok
  defp emit_llm_call(meta, attrs) do
    Events.emit_llm_call(%{
      duration_ms: Map.get(attrs, :duration_ms, 0),
      input_tokens: Map.get(attrs, :input_tokens, 0),
      output_tokens: Map.get(attrs, :output_tokens, 0),
      cache_read_tokens: Map.get(attrs, :cache_read_tokens, 0),
      cache_write_tokens: Map.get(attrs, :cache_write_tokens, 0),
      provider: Atom.to_string(meta.provider),
      model: meta.model
    })
  end

  @spec timed((-> term())) :: {non_neg_integer(), term()}
  defp timed(fun) do
    started = System.monotonic_time(:millisecond)
    result = fun.()
    {max(System.monotonic_time(:millisecond) - started, 0), result}
  end

  @spec format_text_result({:ok, term(), Usage.t(), map()} | {:error, term()}) ::
          {:ok, operation_result()} | {:error, term()}
  defp format_text_result({:ok, response, usage_row, usage_attrs}) do
    content = content_from_response(response)

    {:ok,
     Map.merge(usage_result(usage_row, usage_attrs), %{
       content: content,
       finish_reason: from_response(response, :finish_reason),
       message: from_response(response, :message) || ReqLLM.Context.assistant(content)
     })}
  end

  defp format_text_result({:error, reason}), do: {:error, reason}

  @spec format_object_result({:ok, term(), Usage.t(), map()} | {:error, term()}) ::
          {:ok, operation_result()} | {:error, term()}
  defp format_object_result({:ok, response, usage_row, usage_attrs}) do
    {:ok,
     usage_result(usage_row, usage_attrs)
     |> Map.put(:object, object_from_response(response))}
  end

  defp format_object_result({:error, reason}), do: {:error, reason}

  @spec usage_result(Usage.t(), map()) :: operation_result()
  defp usage_result(%Usage{} = usage_row, usage_attrs) do
    %{
      usage: Map.fetch!(usage_attrs, :raw_usage),
      usage_id: usage_row.id,
      input_tokens: usage_row.input_tokens,
      output_tokens: usage_row.output_tokens,
      cost_micros: usage_row.cost_micros
    }
  end

  @spec usage_attrs(metadata(), map(), non_neg_integer()) :: map()
  defp usage_attrs(meta, usage, duration_ms) do
    {cache_read, cache_write} = cache_tokens(usage)
    input = token_count(usage, :input_tokens, :prompt_tokens)
    output = token_count(usage, :output_tokens, :completion_tokens)
    # Bedrock counts the tokens of the cache apart
    cached = if usage[:input_includes_cached] == false, do: cache_read + cache_write, else: 0

    tokens = %{
      input: input + cached,
      output: output,
      cache_read: cache_read,
      cache_write: cache_write
    }

    %{
      api_id: meta.api_id,
      flow_id: meta.flow_id,
      interface_id: meta.interface_id,
      cache_read_tokens: cache_read,
      cache_write_tokens: cache_write,
      cost_micros: cost_micros(usage, tokens, meta),
      duration_ms: duration_ms,
      input_tokens: input,
      model: meta.model,
      operation: meta.operation,
      organization_id: meta.organization_id,
      output_tokens: output,
      project_id: meta.project_id,
      provider: Atom.to_string(meta.provider),
      raw_usage: usage,
      user_id: meta.user_id
    }
  end

  # Prompt-cache observability: surface Anthropic's cache token fields (under
  # several possible key spellings) on telemetry so cache hit-rate is measurable.
  # `cache_read_tokens` > 0 means the stable prefix was reused; persistent zeros
  # on a long-prefix family signal cache fragmentation (see prompt-caching docs).
  @spec cache_tokens(map()) :: {non_neg_integer(), non_neg_integer()}
  defp cache_tokens(usage) do
    # ReqLLM normalizes provider usage to `cached_tokens` (reads) and
    # `cache_creation_tokens` (writes). The raw Anthropic/`*_input_tokens`
    # spellings are kept as fallbacks in case a provider passes them through.
    read =
      usage_get(usage, :cached_tokens) ||
        usage_get(usage, :cache_read_input_tokens) ||
        usage_get(usage, :cache_read_tokens)

    write =
      usage_get(usage, :cache_creation_tokens) ||
        usage_get(usage, :cache_creation_input_tokens) ||
        usage_get(usage, :cache_write_tokens)

    {coerce_non_negative_integer(read), coerce_non_negative_integer(write)}
  end

  @spec usage_from_response(term()) :: map()
  defp usage_from_response(%ReqLLM.Response{} = response),
    do: ReqLLM.Response.usage(response) || %{}

  defp usage_from_response(%{usage: usage}) when is_map(usage), do: usage
  defp usage_from_response(%{"usage" => usage}) when is_map(usage), do: usage
  defp usage_from_response(_response), do: %{}

  @spec content_from_response(term()) :: String.t()
  defp content_from_response(%ReqLLM.Response{} = response),
    do: ReqLLM.Response.text(response) || ""

  defp content_from_response(%{content: content}) when is_binary(content), do: content
  defp content_from_response(%{"content" => content}) when is_binary(content), do: content
  defp content_from_response(content) when is_binary(content), do: content
  defp content_from_response(_response), do: ""

  @spec from_response(term(), atom()) :: term()
  defp from_response(%{} = response, key), do: Map.get(response, key)
  defp from_response(_response, _key), do: nil

  @spec materialize_stream_response(term(), (String.t() -> term()) | nil) ::
          {:ok, ReqLLM.Response.t() | map()} | {:error, term()}
  defp materialize_stream_response(%ReqLLM.StreamResponse{} = response, callback) do
    ReqLLM.StreamResponse.process_stream(response, on_result: &emit_token(callback, &1))
  end

  defp materialize_stream_response(%{content: content} = answer, callback) do
    emit_token(callback, content)
    {:ok, answer}
  end

  defp materialize_stream_response(stream, callback) when is_list(stream) or is_map(stream) do
    with {:ok, content} <- collect_stream_tokens(stream, callback) do
      {:ok, %{content: content, usage: %{}}}
    end
  end

  defp materialize_stream_response(content, callback) when is_binary(content) do
    emit_token(callback, content)
    {:ok, %{content: content, usage: %{}}}
  end

  defp materialize_stream_response(_response, _callback), do: {:error, :invalid_stream_response}

  @spec collect_stream_tokens(Enumerable.t(), (String.t() -> term()) | nil) ::
          {:ok, String.t()} | {:error, term()}
  defp collect_stream_tokens(stream, callback) do
    content =
      Enum.reduce(stream, "", fn
        {:token, token}, acc when is_binary(token) ->
          emit_token(callback, token)
          acc <> token

        token, acc when is_binary(token) ->
          emit_token(callback, token)
          acc <> token

        _other, acc ->
          acc
      end)

    {:ok, content}
  end

  @spec emit_token((String.t() -> term()) | nil, String.t()) :: :ok
  defp emit_token(callback, token) when is_function(callback, 1) do
    _ = callback.(token)
    :ok
  end

  defp emit_token(_callback, _token), do: :ok

  @spec call_stream_client(
          module(),
          ClientBehaviour.prompt(),
          keyword(),
          (String.t() -> term()) | nil
        ) ::
          {:ok, map()} | {:error, term()}
  defp call_stream_client(client, prompt, provider_opts, callback) do
    case client.stream_text(prompt, provider_opts) do
      {:ok, response} -> materialize_stream_response(response, callback)
      {:error, reason} -> {:error, reason}
    end
  end

  @spec object_from_response(term()) :: map() | nil
  defp object_from_response(%ReqLLM.Response{} = response), do: ReqLLM.Response.object(response)
  defp object_from_response(%{object: object}) when is_map(object), do: object
  defp object_from_response(%{"object" => object}) when is_map(object), do: object
  defp object_from_response(object) when is_map(object), do: object
  defp object_from_response(_response), do: nil

  @spec token_count(map(), atom(), atom()) :: non_neg_integer()
  defp token_count(usage, primary, fallback) do
    usage
    |> usage_get(primary)
    |> Kernel.||(usage_get(usage, fallback))
    |> coerce_non_negative_integer()
  end

  # Some prices depend on the region, the speed or the hour. When the answer does not say them,
  # ReqLLM gives no cost, and a limit of spending would never come. The usual price does
  @spec cost_micros(map(), map(), metadata()) :: Cost.t()
  defp cost_micros(usage, tokens, meta) do
    Cost.from_dollars(usage_get(usage, :total_cost)) ||
      Cost.from_dollars(usage_get(usage, :cost)) || usual_cost(tokens, meta)
  end

  defp usual_cost(%{input: 0, output: 0}, _meta), do: 0

  defp usual_cost(tokens, meta) do
    case ReqLLM.model(meta.model_spec) do
      {:ok, model} -> Cost.from_tokens(tokens, model.cost)
      {:error, _unknown} -> 0
    end
  end

  @spec usage_get(map(), atom()) :: term()
  defp usage_get(usage, key) do
    Map.get(usage, key) || Map.get(usage, Atom.to_string(key))
  end

  @spec coerce_non_negative_integer(term()) :: non_neg_integer()
  defp coerce_non_negative_integer(value) when is_integer(value), do: max(value, 0)
  defp coerce_non_negative_integer(value) when is_float(value), do: value |> round() |> max(0)

  defp coerce_non_negative_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} -> max(integer, 0)
      _ -> 0
    end
  end

  defp coerce_non_negative_integer(_value), do: 0

  @spec object_client(keyword()) :: module() | function()
  defp object_client(opts) do
    Keyword.get(opts, :object_client) ||
      Keyword.get(opts, :structured_client) ||
      Application.get_env(:blackboex, :llm_object_client, ReqLLM.Generation)
  end

  @spec stream_client(keyword(), module()) :: module()
  defp stream_client(opts, fallback) do
    Keyword.get(opts, :stream_client) ||
      Application.get_env(:blackboex, :llm_stream_client) ||
      fallback
  end

  @spec call_object_client(
          module() | function(),
          String.t() | LLMDB.Model.t(),
          ReqLLM.Context.prompt(),
          term(),
          keyword()
        ) ::
          {:ok, term()} | {:error, term()}
  defp call_object_client(fun, model, messages, schema, opts) when is_function(fun, 4) do
    fun.(model, messages, schema, opts)
  end

  defp call_object_client(module, model, messages, schema, opts) when is_atom(module) do
    apply(module, :generate_object, [model, messages, schema, opts])
  end
end

defmodule Blackboex.LLM.Operation do
  @moduledoc """
  Guarded execution path for LLM operations.

  This module owns the common operational guardrails around provider calls:
  circuit breaker checks/recording, aggregate rate limiting, usage persistence,
  cost extraction, and stable metadata normalization.
  """

  alias Blackboex.LLM
  alias Blackboex.LLM.Config
  alias Blackboex.LLM.RateLimiter
  alias Blackboex.LLM.Usage
  alias Blackboex.Telemetry.Events

  @type operation_result :: %{
          optional(:content) => String.t(),
          optional(:object) => map() | nil,
          required(:usage) => map(),
          required(:usage_id) => Ecto.UUID.t(),
          required(:input_tokens) => non_neg_integer(),
          required(:output_tokens) => non_neg_integer(),
          required(:cost_cents) => non_neg_integer()
        }

  @type metadata :: %{
          required(:api_id) => Ecto.UUID.t() | nil,
          required(:model) => String.t(),
          required(:operation) => String.t(),
          required(:organization_id) => Ecto.UUID.t(),
          required(:plan) => atom(),
          required(:project_id) => Ecto.UUID.t(),
          required(:provider) => atom(),
          required(:user_id) => integer() | String.t()
        }

  @internal_opts [
    :api_id,
    :client,
    :model,
    :object_client,
    :operation,
    :organization_id,
    :plan,
    :project_id,
    :provider,
    :structured_client,
    :stream_client,
    :token_callback,
    :user_id
  ]

  @doc """
  Executes a text generation call with circuit/rate/usage guardrails.
  """
  @spec generate_text(String.t(), keyword()) :: {:ok, operation_result()} | {:error, term()}
  def generate_text(prompt, opts \\ []) when is_binary(prompt) and is_list(opts) do
    with {:ok, meta} <- build_metadata(opts),
         :ok <- allow_provider(meta.provider),
         :ok <- check_rate(meta),
         {:ok, client, llm_opts} <- Config.resolve_client(opts) do
      provider_opts = build_provider_opts(llm_opts, opts, meta, include_model?: true)

      execute_and_record(meta, fn ->
        client.generate_text(prompt, provider_opts)
      end)
      |> format_text_result()
    end
  end

  @doc """
  Executes a streaming text generation call with circuit/rate/usage guardrails.
  """
  @spec stream_text(String.t(), keyword()) :: {:ok, operation_result()} | {:error, term()}
  def stream_text(prompt, opts \\ []) when is_binary(prompt) and is_list(opts) do
    with {:ok, meta} <- build_metadata(opts),
         :ok <- allow_provider(meta.provider),
         :ok <- check_rate(meta),
         {:ok, client, llm_opts} <- Config.resolve_client(opts) do
      provider_opts = build_provider_opts(llm_opts, opts, meta, include_model?: true)
      callback = Keyword.get(opts, :token_callback)

      execute_and_record(meta, fn ->
        call_stream_client(stream_client(opts, client), prompt, provider_opts, callback)
      end)
      |> format_text_result()
    end
  end

  @doc """
  Executes a structured object call with circuit/rate/usage guardrails.
  """
  @spec generate_object(ReqLLM.Context.prompt(), keyword() | map() | Zoi.Type.t(), keyword()) ::
          {:ok, operation_result()} | {:error, term()}
  def generate_object(messages, schema, opts \\ []) when is_list(opts) do
    with {:ok, meta} <- build_metadata(opts),
         :ok <- allow_provider(meta.provider),
         :ok <- check_rate(meta),
         {:ok, llm_opts} <- resolve_object_opts(opts) do
      provider_opts = build_provider_opts(llm_opts, opts, meta, include_model?: false)

      execute_and_record(meta, fn ->
        call_object_client(object_client(opts), meta.model, messages, schema, provider_opts)
      end)
      |> format_object_result()
    end
  end

  @spec build_metadata(keyword()) :: {:ok, metadata()} | {:error, term()}
  defp build_metadata(opts) do
    with {:ok, project_id} <- required_opt(opts, :project_id),
         {:ok, organization_id} <- required_opt(opts, :organization_id),
         {:ok, user_id} <- required_opt(opts, :user_id) do
      model = Keyword.get(opts, :model) || Config.default_provider().model

      {:ok,
       %{
         api_id: Keyword.get(opts, :api_id),
         model: model,
         operation: Keyword.get(opts, :operation, "llm_operation"),
         organization_id: organization_id,
         plan: Keyword.get(opts, :plan, :free),
         project_id: project_id,
         provider: Keyword.get(opts, :provider) || provider_from_model(model),
         user_id: user_id
       }}
    end
  end

  @spec required_opt(keyword(), atom()) :: {:ok, term()} | {:error, atom()}
  defp required_opt(opts, key) do
    case Keyword.get(opts, key) do
      nil -> {:error, :"missing_#{key}"}
      "" -> {:error, :"missing_#{key}"}
      value -> {:ok, value}
    end
  end

  @spec allow_provider(atom()) :: :ok | {:error, :llm_circuit_open}
  defp allow_provider(provider) do
    if LLM.allow?(provider), do: :ok, else: {:error, :llm_circuit_open}
  end

  @spec check_rate(metadata()) :: :ok | {:error, :rate_limited}
  defp check_rate(%{user_id: user_id, plan: plan}) do
    RateLimiter.check_rate(to_string(user_id), plan)
  end

  @spec resolve_object_opts(keyword()) :: {:ok, keyword()} | {:error, :not_configured}
  defp resolve_object_opts(opts) do
    cond do
      Keyword.has_key?(opts, :api_key) ->
        {:ok, Keyword.take(opts, [:api_key])}

      is_binary(opts[:project_id]) ->
        case Config.client_for_project(opts[:project_id]) do
          {:ok, _client, llm_opts} -> {:ok, llm_opts}
          {:error, reason} -> {:error, reason}
        end

      true ->
        {:error, :not_configured}
    end
  end

  @spec build_provider_opts(keyword(), keyword(), metadata(), keyword()) :: keyword()
  defp build_provider_opts(llm_opts, opts, meta, include_model?: include_model?) do
    opts
    |> Keyword.drop(@internal_opts)
    |> Keyword.merge(llm_opts)
    |> then(fn provider_opts ->
      if include_model? do
        Keyword.put_new(provider_opts, :model, meta.model)
      else
        provider_opts
      end
    end)
  end

  @spec execute_and_record(metadata(), (-> {:ok, term()} | {:error, term()})) ::
          {:ok, term(), Usage.t(), map()} | {:error, term()}
  defp execute_and_record(meta, fun) do
    {duration_ms, result} = timed(fun)

    case result do
      {:ok, response} ->
        LLM.record_success(meta.provider)
        usage = usage_from_response(response)
        usage_attrs = usage_attrs(meta, usage, duration_ms)

        case LLM.record_usage(usage_attrs) do
          {:ok, usage_row} ->
            emit_llm_call(meta, usage_attrs)
            {:ok, response, usage_row, usage_attrs}

          {:error, changeset} ->
            {:error, {:usage_persistence_failed, changeset}}
        end

      {:error, reason} ->
        LLM.record_failure(meta.provider)
        emit_llm_call(meta, %{duration_ms: duration_ms, input_tokens: 0, output_tokens: 0})
        {:error, normalize_error(reason)}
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
    {:ok,
     usage_result(usage_row, usage_attrs)
     |> Map.put(:content, content_from_response(response))}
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
      cost_cents: usage_row.cost_cents
    }
  end

  @spec usage_attrs(metadata(), map(), non_neg_integer()) :: map()
  defp usage_attrs(meta, usage, duration_ms) do
    {cache_read, cache_write} = cache_tokens(usage)

    %{
      api_id: meta.api_id,
      cache_read_tokens: cache_read,
      cache_write_tokens: cache_write,
      cost_cents: cost_cents(usage),
      duration_ms: duration_ms,
      input_tokens: token_count(usage, :input_tokens, :prompt_tokens),
      model: meta.model,
      operation: meta.operation,
      organization_id: meta.organization_id,
      output_tokens: token_count(usage, :output_tokens, :completion_tokens),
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

  @spec materialize_stream_response(term(), (String.t() -> term()) | nil) ::
          {:ok, map()} | {:error, term()}
  defp materialize_stream_response(%ReqLLM.StreamResponse{} = response, callback) do
    with {:ok, content} <- collect_stream_tokens(ReqLLM.StreamResponse.tokens(response), callback) do
      {:ok, %{content: content, usage: ReqLLM.StreamResponse.usage(response) || %{}}}
    end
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
  rescue
    error ->
      {:error, {:stream_failed, Exception.message(error)}}
  catch
    :exit, reason ->
      {:error, {:stream_failed, reason}}
  end

  @spec emit_token((String.t() -> term()) | nil, String.t()) :: :ok
  defp emit_token(callback, token) when is_function(callback, 1) do
    _ = callback.(token)
    :ok
  end

  defp emit_token(_callback, _token), do: :ok

  @spec call_stream_client(module(), String.t(), keyword(), (String.t() -> term()) | nil) ::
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

  @spec cost_cents(map()) :: non_neg_integer()
  defp cost_cents(usage) do
    usage_get(usage, :cost_cents)
    |> Kernel.||(usage_get(usage, :total_cost_cents))
    |> Kernel.||(cost_dollars_to_cents(usage_get(usage, :total_cost)))
    |> Kernel.||(cost_dollars_to_cents(usage_get(usage, :cost)))
    |> coerce_non_negative_integer()
  end

  @spec usage_get(map(), atom()) :: term()
  defp usage_get(usage, key) do
    Map.get(usage, key) || Map.get(usage, Atom.to_string(key))
  end

  @spec cost_dollars_to_cents(term()) :: non_neg_integer() | nil
  defp cost_dollars_to_cents(value) when is_integer(value), do: value * 100
  defp cost_dollars_to_cents(value) when is_float(value), do: round(value * 100)

  defp cost_dollars_to_cents(value) when is_binary(value) do
    case Float.parse(value) do
      {float, ""} -> round(float * 100)
      _ -> nil
    end
  end

  defp cost_dollars_to_cents(_value), do: nil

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

  @spec normalize_error(term()) :: term()
  defp normalize_error(%{status: 401}), do: :invalid_api_key
  defp normalize_error(%{status: 429}), do: :rate_limited
  defp normalize_error(%{"status" => 401}), do: :invalid_api_key
  defp normalize_error(%{"status" => 429}), do: :rate_limited
  defp normalize_error(%{reason: %{status: 401}}), do: :invalid_api_key
  defp normalize_error(%{reason: %{status: 429}}), do: :rate_limited
  defp normalize_error(reason), do: reason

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
          String.t(),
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

  @spec provider_from_model(String.t()) :: atom()
  defp provider_from_model(model) do
    Enum.find_value(Config.providers(), Config.default_provider().name, fn provider ->
      prefix = Atom.to_string(provider.name) <> ":"

      if String.starts_with?(model, prefix), do: provider.name
    end)
  end
end

defmodule Blackboex.LLM.ReqLLMClient do
  @moduledoc """
  LLM client that calls any provider through ReqLLM.

  The options come from `Blackboex.LLM.Config`: `:model` as `"provider:id"`, and the
  credentials in `:api_key` or `:provider_options`. A call without credentials returns
  `{:error, :missing_api_key}`. Other errors are the ones of ReqLLM, and only
  `Blackboex.LLM.Failure` reads them.
  """

  @behaviour Blackboex.LLM.ClientBehaviour

  alias Blackboex.LLM.ClientBehaviour
  alias Blackboex.LLM.Providers

  # The model's thinking counts toward the limit, so it needs room beyond the answer.
  # Streaming allows more because the connection stays active.
  @max_tokens 16_000
  @max_tokens_streaming 64_000

  @impl true
  @spec generate_text(ClientBehaviour.prompt(), keyword()) ::
          {:ok, ClientBehaviour.answer()}
          | {:error, :missing_api_key | term()}
  def generate_text(prompt, opts \\ []) do
    with :ok <- require_credentials(opts) do
      model = Keyword.fetch!(opts, :model)
      context = context(prompt, opts[:system])

      req_opts = build_req_opts(opts, @max_tokens)

      with {:ok, response} <- ReqLLM.generate_text(model, context, req_opts) do
        {:ok,
         %{
           content: ReqLLM.Response.text(response) || "",
           finish_reason: ReqLLM.Response.finish_reason(response),
           message: response.message,
           usage: response.usage || %{}
         }}
      end
    end
  end

  @impl true
  @spec stream_text(ClientBehaviour.prompt(), keyword()) ::
          {:ok, Enumerable.t()}
          | {:error, :missing_api_key | term()}
  def stream_text(prompt, opts \\ []) do
    with :ok <- require_credentials(opts) do
      model = Keyword.fetch!(opts, :model)
      context = context(prompt, opts[:system])

      req_opts = build_req_opts(opts, @max_tokens_streaming)

      ReqLLM.stream_text(model, context, req_opts)
    end
  end

  @impl true
  @spec embed([String.t()], keyword()) :: {:ok, ClientBehaviour.embeddings()} | {:error, term()}
  def embed(texts, opts) do
    with :ok <- require_credentials(opts) do
      options = opts |> Keyword.drop([:model, :provider]) |> Keyword.put(:return_usage, true)

      with {:ok, %{embedding: vectors, usage: usage}} <-
             ReqLLM.embed(Keyword.fetch!(opts, :model), texts, options),
           do: {:ok, %{vectors: vectors, usage: usage || %{}}}
    end
  end

  # Some providers refuse an empty system message
  @spec context(ClientBehaviour.prompt(), String.t() | nil) :: ReqLLM.Context.t()
  defp context(prompt, system) when is_binary(prompt),
    do: context([ReqLLM.Context.user(prompt)], system)

  defp context(messages, system) when system in [nil, ""], do: ReqLLM.Context.new(messages)

  defp context(messages, system),
    do: ReqLLM.Context.new([ReqLLM.Context.system(system) | messages])

  # Without credentials ReqLLM would use the ones in the environment of the server
  @spec require_credentials(keyword()) :: :ok | {:error, :missing_api_key}
  defp require_credentials(opts) do
    if opts[:api_key] in [nil, ""] and opts[:provider_options] in [nil, []],
      do: {:error, :missing_api_key},
      else: :ok
  end

  @spec build_req_opts(keyword(), pos_integer()) :: keyword()
  defp build_req_opts(opts, max_tokens) do
    req_opts = Keyword.drop(opts, [:model, :provider, :system, :user_id])

    case Providers.max_tokens(opts[:model], max_tokens) do
      nil -> req_opts
      limit -> Keyword.put_new(req_opts, :max_tokens, limit)
    end
  end
end

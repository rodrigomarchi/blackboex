defmodule Blackboex.PlaygroundAgent.CodePipeline do
  @moduledoc """
  Single-file Elixir code pipeline for the Playground AI agent.

  Makes exactly ONE LLM call per run (no validation/fix loops like the API
  pipeline — the Executor sandbox catches runtime errors at execution time).
  Streams tokens through the given callback and returns the extracted code
  plus a short summary.
  """

  require Logger

  alias Blackboex.LLM
  alias Blackboex.LogSanitizer
  alias Blackboex.PlaygroundAgent.CodeParser
  alias Blackboex.PlaygroundAgent.Prompts
  alias Blackboex.PlaygroundAgent.StreamManager

  @llm_user_error "LLM request failed. Please try again."

  @type run_type :: :generate | :edit

  @type result :: %{
          code: String.t(),
          summary: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_cents: non_neg_integer()
        }

  @type opts :: [
          run_id: String.t() | nil,
          token_callback: (String.t() -> :ok) | nil,
          client: module() | nil,
          history: [%{role: String.t(), content: String.t()}] | nil,
          project_id: Ecto.UUID.t() | nil,
          organization_id: Ecto.UUID.t() | nil,
          user_id: integer() | String.t() | nil,
          plan: atom() | nil,
          api_key: String.t() | nil
        ]

  @spec run(run_type(), String.t(), String.t() | nil, opts()) ::
          {:ok, result()} | {:error, :not_configured | String.t()}
  def run(run_type, message, code_before, opts \\ []) when run_type in [:generate, :edit] do
    token_callback = opts[:token_callback]
    run_id = opts[:run_id]
    history = opts[:history] || []

    system = Prompts.system_prompt(run_type)
    prompt = Prompts.user_message(run_type, message, code_before, history: history)

    with {:ok, %{content: content, usage: usage}} <-
           call_llm(prompt, system, token_callback, opts),
         :ok <- maybe_flush(run_id),
         {:ok, code} <- CodeParser.extract_code(content) do
      summary = CodeParser.extract_summary(content)
      {:ok, build_result(code, summary, usage)}
    else
      {:error, :not_configured} ->
        {:error, :not_configured}

      {:error, :no_code_block} ->
        {:error, "model response did not contain an Elixir code block"}

      {:error, reason} when is_binary(reason) ->
        {:error, reason}

      {:error, reason} ->
        Logger.warning("PlaygroundAgent LLM failure: #{LogSanitizer.sanitize(reason)}")
        {:error, @llm_user_error}
    end
  end

  # ── LLM invocation ───────────────────────────────────────────────

  defp call_llm(prompt, system, nil, opts) do
    case LLM.generate_text(prompt, operation_opts(opts, system)) do
      {:ok, %{content: content} = result} ->
        {:ok, %{content: content, usage: usage_from_operation(result)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp call_llm(prompt, system, token_callback, opts)
       when is_function(token_callback, 1) do
    case LLM.stream_text(prompt, operation_opts(opts, system, token_callback: token_callback)) do
      {:ok, %{content: content} = result} ->
        {:ok, %{content: content, usage: usage_from_operation(result)}}

      {:error, reason} ->
        {:error, reason}
    end
  rescue
    e ->
      Logger.debug("Playground stream failed, falling back to sync: #{Exception.message(e)}")
      call_llm(prompt, system, nil, opts)
  end

  defp operation_opts(opts, system, extra \\ []) do
    opts
    |> Keyword.take([
      :api_key,
      :client,
      :model,
      :organization_id,
      :plan,
      :project_id,
      :provider,
      :user_id
    ])
    |> Keyword.merge(system: system, operation: "playground_agent")
    |> Keyword.merge(extra)
  end

  defp maybe_flush(nil), do: :ok

  defp maybe_flush(run_id) when is_binary(run_id) do
    StreamManager.flush_remaining(run_id)
    :ok
  end

  defp build_result(code, summary, usage) do
    %{
      code: code,
      summary: summary,
      input_tokens: Map.get(usage, :input_tokens, 0) || 0,
      output_tokens: Map.get(usage, :output_tokens, 0) || 0,
      cost_cents: Map.get(usage, :cost_cents, 0) || 0
    }
  end

  defp usage_from_operation(result) do
    %{
      input_tokens: result.input_tokens,
      output_tokens: result.output_tokens,
      cost_cents: result.cost_cents
    }
  end
end

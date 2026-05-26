defmodule Blackboex.FlowAgent.DefinitionPipeline do
  @moduledoc """
  Orchestrates a single LLM call for the FlowAgent: builds prompts, streams
  tokens through the `StreamManager`, parses the response with
  `DefinitionParser`, auto-fills any missing node positions via `AutoLayout`,
  and finally validates the resulting definition through the canonical
  `BlackboexFlow` validator.

  Returns `{:ok, %{definition, summary, input_tokens, output_tokens}}` on
  success or `{:error, reason}` on any failure.
  """

  require Logger

  alias Blackboex.FlowAgent.AutoLayout
  alias Blackboex.FlowAgent.DefinitionParser
  alias Blackboex.FlowAgent.Prompts
  alias Blackboex.FlowAgent.StreamManager
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.LLM

  @type run_type :: :generate | :edit

  @type edit_result :: %{
          kind: :edit,
          definition: map(),
          summary: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_cents: non_neg_integer()
        }

  @type explain_result :: %{
          kind: :explain,
          answer: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_cents: non_neg_integer()
        }

  @type result :: edit_result() | explain_result()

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

  @spec run(run_type(), String.t(), map() | nil, opts()) ::
          {:ok, result()}
          | {:error,
             :no_content
             | :not_configured
             | {:invalid_json, term()}
             | {:invalid_flow, String.t()}
             | String.t()
             | term()}
  def run(run_type, message, definition_before, opts \\ [])
      when run_type in [:generate, :edit] do
    token_callback = opts[:token_callback]
    run_id = opts[:run_id]
    history = opts[:history] || []

    system = Prompts.system_prompt(run_type)
    prompt = Prompts.user_message(run_type, message, definition_before, history: history)

    with {:ok, %{content: content, usage: usage}} <-
           call_llm(prompt, system, token_callback, opts),
         :ok <- maybe_flush(run_id) do
      interpret_response(content, usage)
    end
  end

  defp interpret_response(content, usage) do
    case DefinitionParser.classify(content) do
      {:edit, definition, summary} ->
        laid_out = AutoLayout.apply(definition)

        case validate_flow(laid_out) do
          :ok -> {:ok, build_edit_result(laid_out, summary, usage)}
          {:error, reason} -> {:error, reason}
        end

      {:explain, answer} ->
        {:ok, build_explain_result(answer, usage)}

      {:error, reason} ->
        {:error, reason}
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
      Logger.debug("FlowAgent stream failed, falling back to sync: #{Exception.message(e)}")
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
    |> Keyword.merge(system: system, operation: "flow_agent")
    |> Keyword.merge(extra)
  end

  defp maybe_flush(nil), do: :ok

  defp maybe_flush(run_id) when is_binary(run_id) do
    StreamManager.flush_remaining(run_id)
    :ok
  end

  defp validate_flow(definition) do
    case BlackboexFlow.validate(definition) do
      :ok -> :ok
      {:error, reason} -> {:error, {:invalid_flow, reason}}
    end
  end

  defp build_edit_result(definition, summary, usage) do
    %{
      kind: :edit,
      definition: definition,
      summary: summary,
      input_tokens: Map.get(usage, :input_tokens, 0) || 0,
      output_tokens: Map.get(usage, :output_tokens, 0) || 0,
      cost_cents: Map.get(usage, :cost_cents, 0) || 0
    }
  end

  defp build_explain_result(answer, usage) do
    %{
      kind: :explain,
      answer: answer,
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

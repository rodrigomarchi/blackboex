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

  alias Blackboex.Agents.SingleCall
  alias Blackboex.FlowAgent.AutoLayout
  alias Blackboex.FlowAgent.DefinitionParser
  alias Blackboex.FlowAgent.Prompts
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.Knowledge
  alias Blackboex.Tables

  @type run_type :: :generate | :edit

  @type edit_result :: %{
          kind: :edit,
          definition: map(),
          summary: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_micros: non_neg_integer()
        }

  @type explain_result :: %{
          kind: :explain,
          answer: String.t(),
          input_tokens: non_neg_integer(),
          output_tokens: non_neg_integer(),
          cost_micros: non_neg_integer()
        }

  @type result :: edit_result() | explain_result()

  @spec run(run_type(), String.t(), map() | nil, SingleCall.opts()) ::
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
    system = Prompts.system_prompt(run_type)

    prompt =
      Prompts.user_message(run_type, message, definition_before,
        history: opts[:history] || [],
        tables: if(opts[:project_id], do: Tables.list(opts[:project_id]), else: []),
        collections: if(opts[:project_id], do: Knowledge.list(opts[:project_id]), else: [])
      )

    with {:ok, content, usage} <- SingleCall.run("flow_agent", system, prompt, opts) do
      interpret_response(content, usage)
    end
  end

  defp interpret_response(content, usage) do
    case DefinitionParser.classify(content) do
      {:edit, definition, summary} ->
        laid_out = AutoLayout.apply(definition)

        case validate_flow(laid_out) do
          :ok -> {:ok, Map.merge(usage, %{kind: :edit, definition: laid_out, summary: summary})}
          {:error, reason} -> {:error, reason}
        end

      {:explain, answer} ->
        {:ok, Map.merge(usage, %{kind: :explain, answer: answer})}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp validate_flow(definition) do
    case BlackboexFlow.validate(definition) do
      :ok -> :ok
      {:error, reason} -> {:error, {:invalid_flow, reason}}
    end
  end
end

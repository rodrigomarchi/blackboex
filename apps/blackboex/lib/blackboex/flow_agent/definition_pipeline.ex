defmodule Blackboex.FlowAgent.DefinitionPipeline do
  @moduledoc """
  The call of the FlowAgent: builds the prompts, reads the answer with `DefinitionParser`, fills
  any missing position with `AutoLayout`, and validates the definition with `BlackboexFlow`.

  The model hears why a definition is not valid, and corrects it (`Agents.SingleCall`).
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.FlowAgent.AutoLayout
  alias Blackboex.FlowAgent.DefinitionParser
  alias Blackboex.FlowAgent.Prompts
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.FlowExecutor.Check
  alias Blackboex.Knowledge
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Tables

  @type run_type :: :generate | :edit

  @type result ::
          %{kind: :edit, definition: map(), summary: String.t()}
          | %{kind: :explain, answer: String.t()}

  @spec run(run_type(), String.t(), map() | nil, SingleCall.opts()) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, definition_before, opts \\ [])
      when run_type in [:generate, :edit] do
    system = Prompts.system_prompt(run_type)

    prompt =
      Prompts.user_message(run_type, message, definition_before,
        history: opts[:history] || [],
        tables: if(opts[:project_id], do: Tables.list(opts[:project_id]), else: []),
        collections: if(opts[:project_id], do: Knowledge.list(opts[:project_id]), else: [])
      )

    with :ok <- PromptSanitizer.check_size(Jason.encode!(definition_before || %{})) do
      SingleCall.run("flow_agent", system, prompt, opts, &read/1)
    end
  end

  defp read(answer) do
    case DefinitionParser.classify(answer) do
      {:edit, definition, summary} ->
        validate(definition, summary)

      {:explain, answer} ->
        {:ok, %{kind: :explain, answer: answer}}

      {:error, :no_content} ->
        {:error, "The answer is empty."}

      {:error, :open_block} ->
        {:error, "The JSON block does not end. Its last line must be `~~~`."}

      {:error, {:invalid_json, :not_an_object}} ->
        {:error, "The JSON of the flow is not an object."}

      {:error, {:invalid_json, reason}} ->
        {:error, "The JSON of the flow is not valid: #{reason}"}
    end
  end

  # The layout needs the nodes and the edges of a valid flow, and the flow needs the positions
  defp validate(definition, summary) do
    laid_out = AutoLayout.apply(definition)

    with :ok <- BlackboexFlow.validate(laid_out) do
      result = %{kind: :edit, definition: laid_out, summary: summary}

      case Check.run(laid_out) do
        :ok -> {:ok, result}
        {:error, reason} -> cannot_run(reason, result)
      end
    else
      {:error, reason} -> {:error, "The flow is not valid: #{reason}"}
    end
  end

  # A person can finish it in the editor, as the flow that they were writing
  defp cannot_run(reason, result) do
    summary = "#{result.summary} It cannot run yet: #{reason}."
    {:error, "The flow cannot run: #{reason}", %{result | summary: summary}}
  end
end

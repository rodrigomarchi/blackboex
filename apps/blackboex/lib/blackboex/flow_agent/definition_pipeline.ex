defmodule Blackboex.FlowAgent.DefinitionPipeline do
  @moduledoc """
  The call of the FlowAgent: builds the prompts, reads the answer with `DefinitionParser`, fills
  any missing position with `AutoLayout`, and validates the definition with `BlackboexFlow`.

  The model hears why a definition is not valid, and corrects it (`Agents.SingleCall`).

  A flow that can run is then tried with examples of the request (`Proof`), and the model sees what
  came when it is not what they expect. It costs one more call, or two or three when something does not agree.
  """

  alias Blackboex.Agents.SingleCall
  alias Blackboex.Agents.StreamManager
  alias Blackboex.FlowAgent.AutoLayout
  alias Blackboex.FlowAgent.DefinitionParser
  alias Blackboex.FlowAgent.Prompts
  alias Blackboex.FlowAgent.Proof
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.FlowExecutor.Check
  alias Blackboex.Knowledge
  alias Blackboex.LLM.PromptSanitizer
  alias Blackboex.Tables
  alias ReqLLM.Context

  # How many times the model corrects a flow that does something else
  @repairs 2

  @type run_type :: :generate | :edit

  @typedoc """
  `examples` are the ones that passed, as cases for `Blackboex.Quality`. `partial`: some examples still
  do not give what the request seems to ask.
  """
  @type result ::
          %{
            required(:kind) => :edit,
            required(:definition) => map(),
            required(:summary) => String.t(),
            optional(:examples) => [map()],
            optional(:partial) => true
          }
          | %{kind: :explain, answer: String.t()}

  @doc """
  The options are the ones of `SingleCall`, and:

  - `:flow` - where the examples run. Without it nobody tries what the flow does
  - `:on_partial` - gets a flow that can run as soon as there is one
  """
  @spec run(run_type(), String.t(), map() | nil, keyword()) ::
          {:ok, result()} | {:error, String.t()}
  def run(run_type, message, definition_before, opts \\ [])
      when run_type in [:generate, :edit] do
    system = Prompts.system_prompt(run_type)
    tables = if opts[:project_id], do: Tables.list(opts[:project_id]), else: []
    collections = if opts[:project_id], do: Knowledge.list(opts[:project_id]), else: []

    prompt =
      Prompts.user_message(run_type, message, definition_before,
        history: opts[:history] || [],
        tables: tables,
        collections: collections
      )

    with :ok <- PromptSanitizer.check_size(Jason.encode!(definition_before || %{})),
         {:ok, result} <- SingleCall.run("flow_agent", system, prompt, opts, &read/1) do
      if opts[:flow] && result.kind == :edit && Check.run(result.definition) == :ok do
        prove(result, %{
          message: message,
          system: system,
          prompt: prompt,
          opts: opts,
          before: definition_before,
          data: Tables.describe(tables) <> Knowledge.describe(collections)
        })
      else
        {:ok, result}
      end
    end
  end

  # ── What the flow does ─────────────────────────────────────────

  defp prove(result, ctx) do
    if keep = ctx.opts[:on_partial], do: keep.(result)
    doing(ctx, "Reading your request again, to write examples...")

    known = Map.take(ctx, [:before, :data])

    case Proof.understand(ctx.message, result.definition, known, quiet(ctx.opts)) do
      {:ok, understood} ->
        doing(ctx, "Running the flow with the examples...")
        {result, others} = try_out(result, understood.examples, ctx)
        settle(result, others, understood, ctx, @repairs)

      {:error, _reason} ->
        {:ok, say(result, ["The flow did not run with examples, so try it before you use it."])}
    end
  end

  # Only the first answer is worth reading: the others check it
  defp quiet(opts), do: Keyword.drop(opts, [:token_callback, :run_id])

  defp doing(ctx, step),
    do: if(ctx.opts[:run_id], do: StreamManager.reset(ctx.opts[:run_id], step), else: :ok)

  defp try_out(result, examples, ctx) do
    tried = Proof.run(ctx.opts[:flow], result.definition, examples)
    {Map.put(result, :examples, Proof.cases(tried)), Enum.reject(tried, &(&1.status == :right))}
  end

  # An example that stopped says nothing about the flow
  defp settle(result, not_right, understood, ctx, repairs) do
    others = Enum.filter(not_right, &(&1.status == :other))
    right = length(understood.examples) - length(not_right)

    cond do
      others != [] and repairs > 0 -> ask_again(result, others, understood, ctx, repairs)
      others != [] -> {:ok, differs(result, others)}
      true -> {:ok, say(result, passed(right) ++ assumed(understood.assumptions))}
    end
  end

  defp ask_again(result, others, understood, ctx, repairs) do
    doing(ctx, "Some examples gave another answer. Looking at why...")

    messages = [
      Context.user(ctx.prompt),
      Context.assistant("~~~json\n#{Jason.encode!(result.definition)}\n~~~"),
      Context.user(Proof.report(others))
    ]

    case SingleCall.run("flow_agent", ctx.system, messages, quiet(ctx.opts), &read/1) do
      {:ok, %{kind: :edit} = new} ->
        {new, not_right} = try_out(new, understood.examples, ctx)

        # A correction that does not help is not worth another call
        if Enum.count(not_right, &(&1.status == :other)) < length(others),
          do: settle(new, not_right, understood, ctx, repairs - 1),
          else: {:ok, differs(result, others)}

      {:ok, %{kind: :explain, answer: why}} ->
        {:ok, say(result, [why])}

      {:error, _reason} ->
        {:ok, differs(result, others)}
    end
  end

  # ── What the person reads ──────────────────────────────────────

  defp differs(result, others) do
    lines = [
      "Look at it before you accept. Some examples of your request gave another answer:"
      | Proof.differences(others)
    ]

    result |> say(lines) |> Map.put(:partial, true)
  end

  defp passed(0), do: ["The flow did not run with examples, so try it before you use it."]
  defp passed(1), do: ["It ran with 1 example of your request, and gave the right answer."]

  defp passed(count),
    do: ["It ran with #{count} examples of your request, and gave the right answers."]

  defp assumed([]), do: []

  defp assumed(list),
    do: ["Your request did not say this, so the AI decided:" | Enum.map(list, &"- #{&1}")]

  defp say(result, lines),
    do: %{result | summary: "#{result.summary}\n\n#{Enum.join(lines, "\n")}"}

  # ── The answer of the model ────────────────────────────────────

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

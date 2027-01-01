defmodule Blackboex.Agents.PlanGenerator do
  @moduledoc """
  Shared single-artifact plan generator used by every leaf adapter's
  `plan_pipeline/3`. Given the artifact's current content and the user request,
  it drives typed object emission through `Blackboex.LLM.generate_object/3` and
  returns a `Blackboex.Agents.Adapter.plan_result()` (`title` + `markdown` +
  ordered `steps`). It NEVER writes the artifact — the generic `ChainRunner`
  persists the result as a polymorphic draft `Plan`.

  ## Test seam

  `:agent_plan_client` (a 2-arity `fun(run, messages)` returning
  `{:ok, %{title: String.t(), steps: [map()]}}`) bypasses the network in tests.
  """

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Agents.UserPrompt
  alias Blackboex.LLM
  alias Blackboex.LLM.PromptFragments
  alias Blackboex.LLM.PromptSanitizer

  @type spec :: %{
          required(:subject_label) => String.t(),
          required(:user_request) => String.t(),
          optional(:current_content) => String.t(),
          optional(:history) => [UserPrompt.turn()],
          optional(:on_usage) => (map() -> term())
        }

  @system_prompt """
  You are an engineering planner. Given the current state of a single artifact and
  a user request, produce the SMALLEST ordered list of concrete implementation
  steps required to satisfy the request.

  Hard rules:
    * Do NOT write code, JSON definitions, or page content — only the plan.
    * Each step has a short imperative title and 1–4 acceptance_criteria
      describing the observable result (inputs, outputs, validation, edge cases).
    * Keep steps minimal; merge trivially-related work into one step.

  #{PromptFragments.instruction_hierarchy()}
  """

  @plan_schema [
    title: [
      type: :string,
      required: true,
      doc: "Short, human-readable plan title (≤ 80 chars)"
    ],
    steps: [
      type:
        {:list,
         {:map,
          [
            title: [type: :string, required: true, doc: "Imperative step title"],
            acceptance_criteria: [
              type: {:list, :string},
              doc: "1–4 observable acceptance criteria"
            ]
          ]}},
      required: true,
      doc: "Ordered list of implementation steps; at least one"
    ]
  ]

  @spec generate(AgentRun.t(), spec()) ::
          {:ok, Blackboex.Agents.Adapter.plan_result()} | {:error, term()}
  def generate(%AgentRun{} = run, spec) do
    with :ok <- PromptSanitizer.check_size(spec[:current_content] || ""),
         {:ok, object} <- call_backend(run, spec) do
      plan(object["title"] || object[:title], object["steps"] || object[:steps])
    end
  end

  defp plan(title, [_ | _] = steps) when is_binary(title) and title != "",
    do: build_result(title, Enum.filter(steps, &is_map/1))

  defp plan(_title, _steps), do: {:error, "The AI did not write a plan. Try again"}

  # ── backend ────────────────────────────────────────────────────

  defp call_backend(run, spec) do
    messages = build_messages(spec)

    case Application.get_env(:blackboex, :agent_plan_client) do
      fun when is_function(fun, 2) -> fun.(run, messages)
      _ -> do_generate(run, messages, spec[:on_usage])
    end
  end

  defp do_generate(run, messages, on_usage) do
    options = [
      operation: "agent_planner",
      organization_id: run.organization_id,
      project_id: run.project_id,
      user_id: run.user_id,
      max_tokens: 16_000,
      on_usage: on_usage
    ]

    with {:ok, %{object: object}} <- LLM.generate_object(messages, @plan_schema, options),
         do: {:ok, object || %{}}
  end

  # ── prompt ─────────────────────────────────────────────────────

  defp build_messages(spec) do
    label = Map.fetch!(spec, :subject_label)

    content = spec[:current_content] || ""
    current = if content != "", do: UserPrompt.current("content", "`", "", content)

    user_text =
      "Artifact: #{label}\n\n" <>
        UserPrompt.build(Map.fetch!(spec, :user_request),
          history: spec[:history],
          current: current || "The artifact is new and empty.\n\n"
        )

    ReqLLM.Context.new([
      ReqLLM.Context.system(@system_prompt),
      ReqLLM.Context.user(user_text)
    ])
  end

  # ── result assembly ────────────────────────────────────────────

  defp build_result(title, steps) do
    case steps |> Enum.map(&normalize_step/1) |> Enum.reject(&(&1.title == "")) do
      [] ->
        plan(title, nil)

      steps ->
        {:ok,
         %{
           title: title,
           markdown: render_markdown(title, steps),
           steps: steps,
           summary: summary_for(steps)
         }}
    end
  end

  defp normalize_step(step) when is_map(step) do
    %{
      title: trimmed(step[:title] || step["title"]),
      acceptance_criteria:
        list_of_strings(step[:acceptance_criteria] || step["acceptance_criteria"])
    }
  end

  defp trimmed(s) when is_binary(s), do: String.trim(s)
  defp trimmed(_no_text), do: ""

  defp list_of_strings(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp list_of_strings(_), do: []

  defp summary_for([_]), do: "Planned 1 step"
  defp summary_for(steps), do: "Planned #{length(steps)} steps"

  @spec render_markdown(String.t(), [map()]) :: String.t()
  def render_markdown(title, steps) do
    body =
      steps
      |> Enum.with_index(1)
      |> Enum.map_join("\n\n", fn {step, idx} -> render_step(step, idx) end)

    "# #{title}\n\n#{body}\n"
  end

  defp render_step(step, idx) do
    criteria =
      case step.acceptance_criteria do
        [] -> ""
        list -> "\n" <> Enum.map_join(list, "\n", &"   - #{&1}")
      end

    "#{idx}. #{step.title}#{criteria}"
  end
end

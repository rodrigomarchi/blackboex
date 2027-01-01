defmodule Blackboex.Agents.PlanGenerator do
  @moduledoc """
  Shared single-artifact plan generator used by every leaf adapter's
  `plan_pipeline/3`. Given the artifact's current content and the user request,
  it drives typed object emission through `Blackboex.LLM.generate_object/3` and
  returns a `Blackboex.Agents.Adapter.plan_result()` (`title` + `markdown` +
  ordered `steps`). `:data` of the spec says what the project has, such as its tables. It NEVER
  writes the artifact — the generic `ChainRunner` persists the result as a polymorphic draft `Plan`.

  The plan is for the person: what the result does, and what the request did not say. They can
  change its text before they approve it, and the text is what the next run follows.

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
          optional(:data) => String.t(),
          optional(:history) => [UserPrompt.turn()],
          optional(:on_usage) => (map() -> term())
        }

  @system_prompt """
  You write the plan of a change before anybody makes it. The person who asked for it reads the plan, corrects it and
  approves it, and then somebody else builds exactly that. This person may not program. Write in the language of the
  request.

  - Each step is one thing that the result does or has, in the order that the person will see it: a short title,
    and up to 3 details that the person could want to change, such as a limit, a name, or what happens when
    somebody refuses.
  - Write the fewest steps that say everything, and never more than 6. For a change, say only what changes.
  - What the request does not speak of stays as it is now. An assumption never changes it.
  - Say what it does, and never how it is built: nothing about nodes, connections, functions, files or tests.
  - Use what the project already has, with its name.
  - Assumptions are what the request does not say, can be done in more than one way, and changes the result. Choose the
    most simple way and write one short sentence for each. Do not repeat the steps. None is good too.
  - When the request needs something that the project cannot do, never plan it. Plan the nearest way that exists, and say
    in the first assumption what cannot be done.
  - No code, no JSON, and not the content itself.

  #{PromptFragments.instruction_hierarchy()}
  """

  @plan_schema [
    title: [
      type: :string,
      required: true,
      doc: "What the person gets, in a few words (≤ 80 chars)"
    ],
    steps: [
      type:
        {:list,
         {:map,
          [
            title: [type: :string, required: true, doc: "One thing that the result does"],
            details: [type: {:list, :string}, doc: "Up to 3, one short sentence each"]
          ]}},
      required: true,
      doc: "From 1 to 6"
    ],
    assumptions: [
      type: {:list, :string},
      doc: "What the request does not say, and how it will be"
    ]
  ]

  @spec generate(AgentRun.t(), spec()) ::
          {:ok, Blackboex.Agents.Adapter.plan_result()} | {:error, term()}
  def generate(%AgentRun{} = run, spec) do
    with :ok <- PromptSanitizer.check_size(spec[:current_content] || ""),
         {:ok, object} <- call_backend(run, spec) do
      plan(
        object["title"] || object[:title],
        object["steps"] || object[:steps],
        list_of_strings(object["assumptions"] || object[:assumptions])
      )
    end
  end

  defp plan(title, [_ | _] = steps, assumptions) when is_binary(title) and title != "",
    do: build_result(title, Enum.filter(steps, &is_map/1), assumptions)

  defp plan(_title, _steps, _assumptions), do: {:error, "The AI did not write a plan. Try again"}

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
      "What it is: #{label}\n\n#{spec[:data]}" <>
        UserPrompt.build(Map.fetch!(spec, :user_request),
          history: spec[:history],
          current: current || "It is new and empty.\n\n"
        )

    ReqLLM.Context.new([
      ReqLLM.Context.system(@system_prompt),
      ReqLLM.Context.user(user_text)
    ])
  end

  # ── result assembly ────────────────────────────────────────────

  defp build_result(title, steps, assumptions) do
    case steps |> Enum.map(&normalize_step/1) |> Enum.reject(&(&1.title == "")) do
      [] ->
        plan(title, nil, [])

      steps ->
        {:ok,
         %{
           title: title,
           markdown: render_markdown(steps, assumptions),
           steps: steps,
           summary: summary_for(steps)
         }}
    end
  end

  # A step is also a `PlanTask`, whose details are its criteria
  defp normalize_step(step) when is_map(step) do
    %{
      title: trimmed(step[:title] || step["title"]),
      acceptance_criteria: list_of_strings(step[:details] || step["details"])
    }
  end

  defp trimmed(s) when is_binary(s), do: String.trim(s)
  defp trimmed(_no_text), do: ""

  defp list_of_strings(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp list_of_strings(_), do: []

  defp summary_for([_]), do: "Planned 1 step"
  defp summary_for(steps), do: "Planned #{length(steps)} steps"

  @doc "The plan as the text that the person reads and can change."
  @spec render_markdown([map()], [String.t()]) :: String.t()
  def render_markdown(steps, assumptions) do
    body =
      steps
      |> Enum.with_index(1)
      |> Enum.map_join("\n\n", fn {step, idx} -> render_step(step, idx) end)

    body <> render_assumptions(assumptions) <> "\n"
  end

  defp render_assumptions([]), do: ""

  defp render_assumptions(list),
    do: "\n\nYour request did not say this:\n\n" <> Enum.map_join(list, "\n", &"- #{&1}")

  defp render_step(step, idx) do
    criteria =
      case step.acceptance_criteria do
        [] -> ""
        list -> "\n" <> Enum.map_join(list, "\n", &"   - #{&1}")
      end

    "#{idx}. **#{step.title}**#{criteria}"
  end
end

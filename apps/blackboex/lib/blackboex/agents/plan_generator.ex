defmodule Blackboex.Agents.PlanGenerator do
  @moduledoc """
  Shared single-artifact plan generator used by every leaf adapter's
  `plan_pipeline/3`. Given the artifact's current content and the user request,
  it drives typed object emission through `Blackboex.LLM.generate_object/3` and
  returns a `Blackboex.Agents.Adapter.plan_result()` (`title` + `markdown` +
  ordered `steps`). It NEVER writes the artifact — the generic `ChainRunner`
  persists the result as a polymorphic draft `Plan`.

  This is the leaf-subject analogue of `Blackboex.ProjectAgent.Planner` (which
  plans across multiple artifacts); both share the typed-emission +
  `LLM.Operation` discipline.

  ## Test seam

  `:agent_plan_client` (a 2-arity `fun(run, messages)` returning
  `{:ok, %{title: String.t(), steps: [map()]}}`) bypasses the network in tests.
  """

  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.LLM
  alias Blackboex.LLM.PromptSanitizer

  @type spec :: %{
          required(:subject_label) => String.t(),
          required(:user_request) => String.t(),
          optional(:current_content) => String.t()
        }

  @max_content_chars 12_000
  @max_request_chars 10_000
  @default_model "anthropic:claude-sonnet-4-5-20250929"

  @system_prompt """
  You are an engineering planner. Given the current state of a single artifact and
  a user request, produce the SMALLEST ordered list of concrete implementation
  steps required to satisfy the request.

  Hard rules:
    * Do NOT write code, JSON definitions, or page content — only the plan.
    * Each step has a short imperative title and 1–4 acceptance_criteria
      describing the observable result (inputs, outputs, validation, edge cases).
    * Keep steps minimal; merge trivially-related work into one step.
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

  @spec generate(AgentRun.t(), spec(), keyword()) ::
          {:ok, Blackboex.Agents.Adapter.plan_result()} | {:error, term()}
  def generate(%AgentRun{} = run, spec, opts \\ []) do
    messages = build_messages(spec)

    case call_backend(run, messages, opts) do
      {:ok, %{title: title, steps: steps} = backend} when is_binary(title) and is_list(steps) ->
        {:ok, build_result(title, steps, backend)}

      {:ok, other} ->
        {:error, {:invalid_plan_emission, other}}

      {:error, _reason} = err ->
        err
    end
  end

  # ── backend ────────────────────────────────────────────────────

  defp call_backend(run, messages, opts) do
    case Application.get_env(:blackboex, :agent_plan_client) do
      fun when is_function(fun, 2) ->
        with {:ok, %{title: _, steps: _} = obj} <- fun.(run, messages) do
          {:ok, Map.merge(%{input_tokens: 0, output_tokens: 0, cost_cents: 0}, obj)}
        end

      _ ->
        do_generate(run, messages, opts)
    end
  end

  defp do_generate(run, messages, opts) do
    case LLM.generate_object(messages, @plan_schema, operation_opts(run, opts)) do
      {:ok, %{object: object} = res} ->
        with {:ok, %{title: title, steps: steps}} <- validate_object(object) do
          {:ok,
           %{
             title: title,
             steps: steps,
             input_tokens: res[:input_tokens] || 0,
             output_tokens: res[:output_tokens] || 0,
             cost_cents: res[:cost_cents] || 0
           }}
        end

      {:error, :not_configured} ->
        {:error, :planner_backend_not_configured}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp operation_opts(%AgentRun{} = run, opts) do
    [
      model: Application.get_env(:blackboex, :llm_default_model, @default_model),
      operation: "agent_planner",
      organization_id: run.organization_id,
      project_id: run.project_id,
      user_id: run.user_id,
      provider: :anthropic,
      plan: opts[:plan] || :free,
      max_tokens: 2048,
      temperature: 0.2,
      provider_options: [anthropic_structured_output_mode: :tool_strict]
    ]
  end

  # ── prompt ─────────────────────────────────────────────────────

  defp build_messages(spec) do
    label = Map.fetch!(spec, :subject_label)

    request =
      PromptSanitizer.sanitize(Map.fetch!(spec, :user_request), max_chars: @max_request_chars)

    content =
      spec
      |> Map.get(:current_content, "")
      |> PromptSanitizer.sanitize(max_chars: @max_content_chars)

    user_text = """
    Artifact: #{label}

    Current content:
    #{content_or_empty(content)}

    User request:
    #{request}
    """

    ReqLLM.Context.new([
      ReqLLM.Context.system(@system_prompt),
      ReqLLM.Context.user(user_text)
    ])
  end

  defp content_or_empty(""), do: "(empty — this is a new artifact)"
  defp content_or_empty(content), do: content

  # ── result assembly ────────────────────────────────────────────

  defp build_result(title, steps, backend) do
    norm_steps = steps |> Enum.map(&normalize_step/1) |> Enum.reject(&(&1.title == ""))

    %{
      title: title,
      markdown: render_markdown(title, norm_steps),
      steps: norm_steps,
      summary: summary_for(norm_steps),
      input_tokens: backend[:input_tokens] || 0,
      output_tokens: backend[:output_tokens] || 0,
      cost_cents: backend[:cost_cents] || 0
    }
  end

  defp normalize_step(step) when is_map(step) do
    %{
      title: trimmed(step[:title] || step["title"]),
      acceptance_criteria:
        list_of_strings(step[:acceptance_criteria] || step["acceptance_criteria"])
    }
  end

  defp trimmed(nil), do: ""
  defp trimmed(s) when is_binary(s), do: String.trim(s)

  defp list_of_strings(list) when is_list(list), do: Enum.filter(list, &is_binary/1)
  defp list_of_strings(_), do: []

  defp summary_for([]), do: "Planned 0 steps"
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

  # ── validation (production emission) ───────────────────────────

  defp validate_object(object) when is_map(object) do
    title = object["title"] || object[:title]
    steps = object["steps"] || object[:steps] || []

    if is_binary(title) and String.trim(title) != "" and is_list(steps) do
      {:ok, %{title: title, steps: steps}}
    else
      {:error, {:invalid_plan_emission, object}}
    end
  end

  defp validate_object(other), do: {:error, {:invalid_plan_emission, other}}
end

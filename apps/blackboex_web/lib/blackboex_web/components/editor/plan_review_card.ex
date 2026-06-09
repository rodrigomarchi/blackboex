defmodule BlackboexWeb.Components.Editor.PlanReviewCard do
  @moduledoc """
  Reusable review surface for a single-artifact (leaf) plan: the inline
  "Plan drafted → Approve / Discard" card and the "Plan first" composer toggle.

  Both are pure compositions of existing primitives (`<.panel>`, `<.badge>`,
  `<.button>`, `<.icon>`) — no screen-dedicated markup. Shared by every leaf
  editor chat (Flow / Page / Playground via `AgentChat`, and the API chat).

  ## Event contract (parent LiveView)

    * `phx-click="approve_plan"`   — approve the draft and start the build
    * `phx-click="discard_plan"`   — drop the draft
    * `phx-click="toggle_plan_first"` — flip plan-before-build mode
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Shared.Panel

  @typedoc "A leaf plan step: a title plus optional acceptance criteria."
  @type step :: %{optional(:title) => String.t(), optional(:acceptance_criteria) => [String.t()]}

  attr :title, :string, required: true
  attr :status, :string, default: "draft"
  attr :steps, :list, default: [], doc: "List of `%{title, acceptance_criteria}` step maps."
  attr :approve_event, :string, default: "approve_plan"
  attr :discard_event, :string, default: "discard_plan"
  attr :disabled, :boolean, default: false

  @spec plan_review_card(map()) :: Phoenix.LiveView.Rendered.t()
  def plan_review_card(assigns) do
    ~H"""
    <.panel
      variant="default"
      class="space-y-3 border-primary/40 bg-primary/5"
      data-role="plan-review-card"
    >
      <div class="flex items-start justify-between gap-3">
        <div class="space-y-1 min-w-0">
          <div class="flex items-center gap-2">
            <.icon name="hero-document-text" class="size-4 text-primary shrink-0" />
            <span class="text-xs font-semibold uppercase tracking-wide text-primary">
              Plan drafted
            </span>
          </div>
          <h3 class="text-sm font-semibold text-foreground">{@title}</h3>
        </div>
        <.badge variant="status" size="xs" class={"shrink-0 #{status_class(@status)}"}>
          {String.upcase(@status)}
        </.badge>
      </div>

      <ol :if={@steps != []} class="space-y-2 text-xs" data-role="plan-steps">
        <li :for={{step, idx} <- Enum.with_index(@steps)} class="flex items-start gap-2">
          <span class="shrink-0 mt-0.5 inline-flex size-5 items-center justify-center rounded-full bg-background text-2xs font-mono text-muted-foreground border">
            {idx + 1}
          </span>
          <div class="min-w-0 flex-1 space-y-1">
            <div class="text-xs font-medium text-foreground">{step_title(step)}</div>
            <ul
              :if={step_criteria(step) != []}
              class="ml-1 list-disc space-y-0.5 pl-4 text-2xs text-muted-foreground"
              data-role="step-criteria"
            >
              <li :for={criterion <- step_criteria(step)}>{criterion}</li>
            </ul>
          </div>
        </li>
      </ol>

      <div
        :if={@status == "draft"}
        class="flex items-center justify-end gap-2 pt-2 border-t border-primary/20"
      >
        <.button
          type="button"
          variant="ghost-muted"
          size="compact"
          phx-click={@discard_event}
          disabled={@disabled}
          class="rounded-md"
        >
          Discard
        </.button>
        <.button
          type="button"
          variant="primary"
          size="compact"
          phx-click={@approve_event}
          disabled={@disabled}
          class="rounded-md"
        >
          Approve &amp; build
        </.button>
      </div>
    </.panel>
    """
  end

  attr :active, :boolean, default: false
  attr :disabled, :boolean, default: false
  attr :event, :string, default: "toggle_plan_first"

  @doc """
  The "Plan first" composer toggle. When active, the next message drafts a
  reviewable plan instead of implementing directly.
  """
  @spec plan_first_toggle(map()) :: Phoenix.LiveView.Rendered.t()
  def plan_first_toggle(assigns) do
    ~H"""
    <div class="flex items-center justify-between px-1" data-role="plan-first-toggle">
      <span class="text-2xs text-muted-foreground">Draft a plan before building</span>
      <.button
        type="button"
        variant={if @active, do: "primary", else: "ghost-muted"}
        size="compact"
        phx-click={@event}
        disabled={@disabled}
        class="gap-1 rounded-md"
        aria-pressed={to_string(@active)}
      >
        <.icon
          name={if @active, do: "hero-check-circle", else: "hero-light-bulb"}
          class="size-3"
        />
        {if @active, do: "Plan first: on", else: "Plan first: off"}
      </.button>
    </div>
    """
  end

  defp step_title(step), do: Map.get(step, :title) || Map.get(step, "title") || ""

  defp step_criteria(step),
    do: Map.get(step, :acceptance_criteria) || Map.get(step, "acceptance_criteria") || []

  defp status_class("draft"), do: "bg-primary/15 text-primary"
  defp status_class("approved"), do: "bg-info/15 text-info-foreground"
  defp status_class("running"), do: "bg-info/15 text-info-foreground"
  defp status_class("done"), do: "bg-success/15 text-success-foreground"
  defp status_class("failed"), do: "bg-destructive/15 text-destructive"
  defp status_class(_), do: "bg-muted text-muted-foreground"
end

defmodule BlackboexWeb.Components.Editor.PlanReviewCard do
  @moduledoc """
  Reusable review surface for a single-artifact (leaf) plan: the inline
  "Plan → Change it / Approve / Discard" card and the "Plan first" composer toggle.

  Both are pure compositions of existing primitives (`<.panel>`,
  `<.button>`, `<.icon>`) — no screen-dedicated markup. Shared by every leaf
  editor chat (Flow / Page / Playground via `AgentChat`, and the API chat).

  ## Event contract (parent LiveView)

    * `phx-click="edit_plan"`      — change between the text and the field to edit it
    * `phx-change="change_plan"`   — the new text, under `"plan"`
    * `phx-click="approve_plan"`   — approve the draft and start the build
    * `phx-click="discard_plan"`   — drop the draft
    * `phx-click="toggle_plan_first"` — flip plan-before-build mode
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Markdown
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.InlineTextarea

  attr :plan, :map, required: true, doc: "from `BlackboexWeb.Hooks.PlanReview.pending/2`"
  attr :disabled, :boolean, default: false

  @spec plan_review_card(map()) :: Phoenix.LiveView.Rendered.t()
  def plan_review_card(assigns) do
    ~H"""
    <.panel
      variant="default"
      class="flex min-h-0 flex-col gap-3 border-primary/40 bg-primary/5"
      data-role="plan-review-card"
    >
      <div class="flex shrink-0 items-start justify-between gap-3">
        <div class="min-w-0 space-y-1">
          <div class="flex items-center gap-2">
            <.icon name="hero-document-text" class="size-4 shrink-0 text-primary" />
            <span class="text-xs font-semibold uppercase tracking-wide text-primary">Plan</span>
          </div>
          <h3 class="text-sm font-semibold text-foreground">{@plan.title}</h3>
        </div>
        <.button
          type="button"
          variant="outline"
          size="compact"
          phx-click="edit_plan"
          disabled={@disabled}
          class="shrink-0 gap-1 rounded-md"
        >
          <.icon
            name={if @plan.editing, do: "hero-eye", else: "hero-pencil-square"}
            class="size-3.5 text-accent-amber"
          />
          {if @plan.editing, do: "See it", else: "Change it"}
        </.button>
      </div>

      <.form
        :if={@plan.editing}
        for={%{}}
        id="plan-form"
        phx-change="change_plan"
        class="flex min-h-0 flex-col"
      >
        <.inline_textarea
          name="plan"
          value={@plan.markdown}
          rows="14"
          maxlength="50000"
          phx-debounce="blur"
          aria-label="Plan"
          class="min-h-0 text-xs leading-relaxed"
        />
      </.form>
      <%!-- The buttons below are always on the screen, whatever the size of the plan and of the panel --%>
      <div :if={!@plan.editing} class="max-h-[40vh] min-h-0 overflow-y-auto" data-role="plan-text">
        <.markdown content={@plan.markdown} />
      </div>

      <div class="flex shrink-0 items-center justify-end gap-2 border-t border-primary/20 pt-2">
        <.button
          type="button"
          variant="ghost-muted"
          size="compact"
          phx-click="discard_plan"
          disabled={@disabled}
          class="rounded-md"
        >
          Discard
        </.button>
        <.button
          type="button"
          variant="primary"
          size="compact"
          phx-click="approve_plan"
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
    <div class="flex shrink-0 items-center justify-between px-1" data-role="plan-first-toggle">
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
end

defmodule BlackboexWeb.Components.FlowEditor.StepList do
  @moduledoc """
  Steps of a flow with their icon, and what happens to each one: before running again, or after
  the test of a fix.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.FlowLive.ExecutionHelpers, only: [node_icon: 1]

  @states %{
    saved: {"Saved result", "hero-archive-box-micro", "text-muted-foreground"},
    runs: {"Runs", "hero-play-micro", "text-accent-emerald"},
    calls: {"Runs, acts outside the flow", "hero-globe-alt-micro", "text-accent-orange"},
    worked: {"Works", "hero-check-micro", "text-accent-emerald"},
    answered: {"Saved answer", "hero-archive-box-micro", "text-accent-sky"},
    failed: {"Fails", "hero-x-mark-micro", "text-destructive"},
    stopped: {"Not called", "hero-hand-raised-micro", "text-accent-amber"}
  }

  attr :type, :string, required: true
  attr :class, :any, default: nil

  @spec step_icon(map()) :: Phoenix.LiveView.Rendered.t()
  def step_icon(assigns) do
    assigns = assign(assigns, :meta, node_icon(assigns.type))

    ~H"""
    <span
      class={["flex size-6 shrink-0 items-center justify-center rounded-md", @class]}
      style={"background: #{@meta.color}20; color: #{@meta.color};"}
    >
      <.icon name={@meta.icon} class="size-3.5" />
    </span>
    """
  end

  attr :steps, :list,
    required: true,
    doc: "maps with `:id`, `:type`, `:name` and `:state`: #{Enum.join(Map.keys(@states), ", ")}"

  attr :rest, :global

  @spec step_list(map()) :: Phoenix.LiveView.Rendered.t()
  def step_list(assigns) do
    assigns = assign(assigns, :states, @states)

    ~H"""
    <ol class="divide-y overflow-hidden rounded-lg border bg-card" {@rest}>
      <li
        :for={step <- @steps}
        class="flex items-center gap-2.5 px-3 py-2"
        data-role="step"
        data-node-id={step.id}
        data-state={step.state}
      >
        <% {label, icon, color} = @states[step.state] %>
        <.step_icon type={step.type} class={step.state == :saved && "opacity-50"} />
        <span class={[
          "min-w-0 flex-1 truncate text-xs font-medium",
          step.state == :saved && "text-muted-foreground"
        ]}>
          {step.name}
        </span>
        <span class={["flex shrink-0 items-center gap-1 text-2xs font-medium", color]}>
          <.icon name={icon} class="size-3" /> {label}
        </span>
      </li>
    </ol>
    """
  end
end

defmodule BlackboexWeb.Components.Shared.LimitBar do
  @moduledoc "How much of a monthly limit of AI is gone: a bar, and the same in words."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1]

  attr :status, :map, required: true, doc: "from `Blackboex.LLM.spending_status/1`"
  attr :class, :any, default: nil

  @spec limit_bar(map()) :: Phoenix.LiveView.Rendered.t()
  def limit_bar(assigns) do
    ~H"""
    <div class={@class} data-role="spending-limit" data-level={@status.level}>
      <div class={["h-2 overflow-hidden rounded-full", track(@status.level)]}>
        <div
          class={["h-full rounded-full", fill(@status.level)]}
          style={"width: #{min(@status.percent, 100)}%"}
        />
      </div>
      <p class="mt-2 flex items-center gap-1.5 text-sm">
        <.icon name={icon_of(@status.level)} class={["size-4", color(@status.level)]} />
        <span><b>{@status.percent}%</b> of {format_cost(@status.limit)}</span>
        <span class="text-muted-foreground">· {left(@status)}</span>
      </p>
    </div>
    """
  end

  defp left(%{level: :reached}), do: "AI stopped"
  defp left(status), do: "#{format_cost(status.limit - status.spent)} left"

  defp fill(:ok), do: "bg-primary"
  defp fill(:near), do: "bg-warning"
  defp fill(:reached), do: "bg-destructive"

  defp track(:ok), do: "bg-primary/15"
  defp track(:near), do: "bg-warning/15"
  defp track(:reached), do: "bg-destructive/15"

  defp color(:ok), do: "text-accent-emerald"
  defp color(:near), do: "text-warning-foreground"
  defp color(:reached), do: "text-destructive"

  defp icon_of(:ok), do: "hero-check-circle"
  defp icon_of(:near), do: "hero-exclamation-triangle"
  defp icon_of(:reached), do: "hero-no-symbol"
end

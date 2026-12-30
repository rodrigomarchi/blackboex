defmodule BlackboexWeb.Components.Shared.SpendingBanner do
  @moduledoc """
  Says at the top of the pages of a project that a limit of AI spending is close, or that AI
  stopped because of it. The layouts show it with what `Hooks.SpendingWarnings` found.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1]

  attr :warnings, :list, required: true, doc: "from `Blackboex.LLM.spending_warnings/2`"
  attr :path, :string, required: true, doc: "the page of the spending"

  @spec spending_banner(map()) :: Phoenix.LiveView.Rendered.t()
  def spending_banner(assigns) do
    ~H"""
    <div
      :for={warning <- @warnings}
      role="status"
      data-role="spending-banner"
      data-level={warning.level}
      class={[
        "flex shrink-0 flex-wrap items-center gap-x-3 gap-y-1 border-b px-4 py-2 text-sm",
        if(warning.level == :reached,
          do: "border-destructive/40 bg-destructive/10 text-destructive",
          else: "border-warning/40 bg-warning/10 text-warning-foreground"
        )
      ]}
    >
      <.icon
        name={if warning.level == :reached, do: "hero-no-symbol", else: "hero-exclamation-triangle"}
        class="size-4 shrink-0"
      />
      <span class="font-semibold">{title(warning)}</span>
      <span class="min-w-0 flex-1">{explanation(warning)}</span>
      <.link navigate={@path} class="inline-flex items-center gap-1 font-medium underline">
        See the spending <.icon name="hero-arrow-right-mini" class="size-3.5" />
      </.link>
    </div>
    """
  end

  defp title(%{level: :reached, scope: scope}), do: "AI stopped in this #{scope}"
  defp title(%{scope: scope}), do: "This #{scope} is close to its limit of AI spending"

  defp explanation(%{level: :reached} = warning) do
    "It spent #{format_cost(warning.spent)}, and its limit is #{format_cost(warning.limit)} a " <>
      "month. It works again on #{next_month()}, or when somebody raises the limit."
  end

  defp explanation(warning) do
    "It spent #{format_cost(warning.spent)} of #{format_cost(warning.limit)} (#{warning.percent}%). " <>
      "When it gets there, AI stops until #{next_month()}."
  end

  defp next_month,
    do: Date.utc_today() |> Date.end_of_month() |> Date.add(1) |> Calendar.strftime("%B %-d")
end

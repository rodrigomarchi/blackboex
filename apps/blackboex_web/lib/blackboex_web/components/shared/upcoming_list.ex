defmodule BlackboexWeb.Components.Shared.UpcomingList do
  @moduledoc "What comes next, in order. The dots use the text color and the first one is strong."
  use BlackboexWeb.Component

  attr :items, :list, required: true, doc: "`{label, note}` tuples"
  attr :class, :any, default: "text-primary"

  @spec upcoming_list(map()) :: Phoenix.LiveView.Rendered.t()
  def upcoming_list(assigns) do
    ~H"""
    <ol class={["space-y-2 text-xs", @class]} data-role="upcoming-list">
      <li :for={{{label, note}, index} <- Enum.with_index(@items)} class="flex items-center gap-2.5">
        <span class={[
          "size-2 shrink-0 rounded-full",
          if(index == 0, do: "bg-current", else: "bg-current/35")
        ]} />
        <span class={["flex-1 tabular-nums text-foreground", index == 0 && "font-semibold"]}>
          {label}
        </span>
        <span class="text-muted-foreground">{note}</span>
      </li>
    </ol>
    """
  end
end

defmodule BlackboexWeb.Components.UI.Switch do
  @moduledoc """
  On/off switch for something that changes at once, without a save button.

      <.switch checked={@schedule.enabled} label="Pause" phx-click="toggle" phx-value-id={@id} />
  """
  use BlackboexWeb.Component

  attr :checked, :boolean, required: true
  attr :label, :string, required: true, doc: "read by screen readers and shown on hover"
  attr :class, :any, default: nil
  attr :rest, :global, include: ~w(disabled value)

  @spec switch(map()) :: Phoenix.LiveView.Rendered.t()
  def switch(assigns) do
    ~H"""
    <button
      type="button"
      role="switch"
      aria-checked={to_string(@checked)}
      aria-label={@label}
      title={@label}
      class={
        classes([
          "relative inline-flex h-5 w-9 shrink-0 items-center rounded-full transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 disabled:opacity-50",
          if(@checked, do: "bg-success", else: "bg-muted-foreground/30"),
          @class
        ])
      }
      {@rest}
    >
      <span class={[
        "size-4 rounded-full bg-white shadow transition-transform",
        if(@checked, do: "translate-x-[1.125rem]", else: "translate-x-0.5")
      ]} />
    </button>
    """
  end
end

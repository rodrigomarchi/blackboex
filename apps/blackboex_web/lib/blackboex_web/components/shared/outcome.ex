defmodule BlackboexWeb.Components.Shared.Outcome do
  @moduledoc """
  How something ended, in one look: an icon, a title and what to do next. For a short message
  use `alert_banner`.
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Icon

  @tones %{
    "success" => %{box: "border-success/40 bg-success/5", icon: "bg-success/15 text-success"},
    "error" => %{
      box: "border-destructive/40 bg-destructive/5",
      icon: "bg-destructive/15 text-destructive"
    },
    "warning" => %{box: "border-warning/40 bg-warning/5", icon: "bg-warning/15 text-warning"},
    "ai" => %{
      box: "border-accent-violet/40 bg-accent-violet/5",
      icon: "bg-accent-violet/15 text-accent-violet"
    },
    "default" => %{box: "border-border bg-card", icon: "bg-muted text-muted-foreground"}
  }

  attr :tone, :string, values: Map.keys(@tones), default: "default"
  attr :icon, :string, required: true
  attr :busy, :boolean, default: false, doc: "the icon turns while it works"
  attr :title, :string, required: true
  attr :rest, :global
  slot :inner_block
  slot :actions

  @spec outcome(map()) :: Phoenix.LiveView.Rendered.t()
  def outcome(assigns) do
    assigns = assign(assigns, :look, @tones[assigns.tone])

    ~H"""
    <div class={["rounded-xl border p-3", @look.box]} {@rest}>
      <div class="flex items-start gap-3">
        <span class={["flex size-8 shrink-0 items-center justify-center rounded-lg", @look.icon]}>
          <.icon name={@icon} class={["size-4", @busy && "animate-spin"]} />
        </span>
        <div class="min-w-0 flex-1 space-y-1 pt-1.5">
          <p class="text-sm font-semibold leading-5">{@title}</p>
          <div
            :if={@inner_block != []}
            class="space-y-2 break-words text-xs leading-relaxed text-muted-foreground"
          >
            {render_slot(@inner_block)}
          </div>
        </div>
      </div>
      <div :if={@actions != []} class="mt-3 flex flex-wrap gap-2">{render_slot(@actions)}</div>
    </div>
    """
  end
end

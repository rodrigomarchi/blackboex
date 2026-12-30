defmodule BlackboexWeb.Components.Shared.SitePreview do
  @moduledoc """
  The site of somebody else, as gray lines. `<.site_preview>` is a small window with it, to show
  where something of ours goes: in the text, or in the corner.
  """
  use BlackboexWeb.Component

  attr :address, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, doc: "goes in the middle of the text"
  slot :corner, doc: "goes over the page, at the bottom"

  @spec site_preview(map()) :: Phoenix.LiveView.Rendered.t()
  def site_preview(assigns) do
    ~H"""
    <div class={["overflow-hidden rounded-xl border", @class]} data-role="site-preview">
      <div class="flex items-center gap-1.5 border-b bg-card px-3 py-2">
        <span :for={_ <- 1..3} class="size-2 rounded-full bg-muted-foreground/30" />
        <span class="ml-2 truncate rounded bg-muted px-2 py-0.5 text-2xs text-muted-foreground">
          {@address}
        </span>
      </div>
      <div class="relative bg-white">
        <.site_lines class="p-5" small>{render_slot(@inner_block)}</.site_lines>
        <div class="absolute bottom-3 right-3">{render_slot(@corner)}</div>
      </div>
    </div>
    """
  end

  attr :class, :any, default: nil
  attr :small, :boolean, default: false
  slot :inner_block

  @spec site_lines(map()) :: Phoenix.LiveView.Rendered.t()
  def site_lines(assigns) do
    ~H"""
    <div class={[if(@small, do: "space-y-3", else: "space-y-8"), @class]}>
      <div class="flex items-center justify-between" aria-hidden="true">
        <span class={["rounded bg-zinc-800", if(@small, do: "h-2.5 w-14", else: "h-6 w-32")]} />
        <span class="flex gap-3">
          <span
            :for={_ <- 1..3}
            class={["rounded bg-zinc-200", if(@small, do: "h-1.5 w-7", else: "h-3 w-16")]}
          />
        </span>
      </div>
      <div
        class={[
          "rounded-lg bg-linear-to-br from-zinc-200 to-zinc-100",
          if(@small, do: "h-16", else: "h-56")
        ]}
        aria-hidden="true"
      />
      <div class={if @small, do: "space-y-1.5", else: "space-y-3"} aria-hidden="true">
        <span
          :for={width <- ~w(w-full w-11/12 w-2/3)}
          class={["block rounded bg-zinc-200", width, if(@small, do: "h-1.5", else: "h-3")]}
        />
      </div>
      {render_slot(@inner_block)}
    </div>
    """
  end
end

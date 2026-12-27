defmodule BlackboexWeb.Components.UI.Disclosure do
  @moduledoc """
  A section that the user opens and closes, built on `<details>`. It needs no JavaScript hook.

  The browser keeps the state: an update of the page never closes a section that the user
  opened. `open` counts only when the element appears, so give a new `id` to start again.

  ## Examples

      <.disclosure id="advanced" title="Advanced">
        <:description>Most people never need these.</:description>
        ...
      </.disclosure>
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Icon

  alias Phoenix.LiveView.JS

  attr :id, :string, required: true
  attr :title, :string, required: true
  attr :open, :boolean, default: false, doc: "state when the element appears"
  attr :badge, :string, default: nil, doc: "short text next to the title, such as a count"
  attr :class, :any, default: nil
  attr :rest, :global

  slot :description
  slot :inner_block, required: true

  @spec disclosure(map()) :: Phoenix.LiveView.Rendered.t()
  def disclosure(assigns) do
    ~H"""
    <details
      id={@id}
      open={@open}
      phx-mounted={JS.ignore_attributes("open")}
      class={classes(["group rounded-md border border-border", @class])}
      {@rest}
    >
      <summary class="flex cursor-pointer select-none list-none items-center gap-2 px-3 py-2 text-sm font-medium [&::-webkit-details-marker]:hidden">
        <.icon
          name="hero-chevron-right"
          class="size-4 text-muted-foreground transition-transform group-open:rotate-90"
        />
        {@title}
        <.badge :if={@badge} variant="secondary">{@badge}</.badge>
      </summary>
      <div class="space-y-3 border-t border-border p-3">
        <p :if={@description != []} class="text-muted-caption">{render_slot(@description)}</p>
        {render_slot(@inner_block)}
      </div>
    </details>
    """
  end
end

defmodule BlackboexWeb.Components.Shared.CopyLink do
  @moduledoc "An address to share: read it, copy it with a click, or open it in another tab."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Button
  import BlackboexWeb.Components.Icon

  alias Phoenix.LiveView.JS

  attr :url, :string, required: true
  attr :label, :string, default: "Copy the link"
  attr :open, :boolean, default: true, doc: "shows the button that opens it"
  attr :class, :any, default: nil
  attr :rest, :global

  @spec copy_link(map()) :: Phoenix.LiveView.Rendered.t()
  def copy_link(assigns) do
    ~H"""
    <div
      class={
        classes(["flex items-center gap-1 rounded-lg border bg-background py-1 pl-3 pr-1", @class])
      }
      {@rest}
    >
      <.icon name="hero-link-mini" class="size-3.5 shrink-0 text-muted-foreground" />
      <span class="min-w-0 flex-1 select-all truncate font-mono text-xs" data-role="url">{@url}</span>
      <.copy_button url={@url} label={@label} />
      <.button
        :if={@open}
        variant="ghost-muted"
        size="icon-sm"
        href={@url}
        target="_blank"
        title="Open"
        aria-label="Open"
      >
        <.icon name="hero-arrow-top-right-on-square" class="size-4" />
      </.button>
    </div>
    """
  end

  attr :url, :string, required: true
  attr :label, :string, default: "Copy the link"

  @doc "Only the button. Its icon says that the address was copied."
  @spec copy_button(map()) :: Phoenix.LiveView.Rendered.t()
  def copy_button(assigns) do
    ~H"""
    <.button
      type="button"
      variant="ghost-muted"
      size="icon-sm"
      phx-click={
        JS.dispatch("phx:copy_to_clipboard", detail: %{text: @url})
        |> JS.hide(to: {:inner, "[data-copy]"})
        |> JS.show(to: {:inner, "[data-copied]"}, display: "inline-flex")
      }
      phx-mouseleave={
        JS.show(to: {:inner, "[data-copy]"}, display: "inline-flex")
        |> JS.hide(to: {:inner, "[data-copied]"})
      }
      title={@label}
      aria-label={@label}
    >
      <span data-copy class="inline-flex"><.icon name="hero-clipboard-document" class="size-4" /></span>
      <span data-copied class="hidden"><.icon name="hero-check" class="size-4 text-success" /></span>
    </.button>
    """
  end
end

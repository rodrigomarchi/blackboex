defmodule BlackboexWeb.Components.Shared.ThingHeader do
  @moduledoc """
  The header of the screen of one thing: back to its list, its name, how it is and what to do with it.
  The name opens a search to go to another thing of the same kind.

      <.thing_header kind={:tables} thing={@table} scope={@current_scope}>
        <:badge>...</:badge>
        <:actions><.header_action icon="hero-cog-6-tooth" label="Settings" navigate={@path} /></:actions>
      </.thing_header>
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.Page
  import BlackboexWeb.Components.Shared.ViewOnly

  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Shared.ThingSwitcher

  attr :kind, :atom, required: true, doc: "of `BlackboexWeb.Things`"
  attr :thing, :map, required: true
  attr :scope, :map, required: true
  slot :badge
  slot :actions

  @spec thing_header(map()) :: Phoenix.LiveView.Rendered.t()
  def thing_header(assigns) do
    area = Areas.get(assigns.kind)
    assigns = assign(assigns, area: area, base: Areas.path(area, assigns.scope))

    ~H"""
    <.page_header back_path={@base} back_label={"All #{Areas.many(@area)}"}>
      <:heading>
        <.live_component
          module={ThingSwitcher}
          id="thing-switcher"
          kind={@kind}
          thing={@thing}
          scope={@scope}
          area={@area}
          base={@base}
        />
      </:heading>
      <:badge>{render_slot(@badge)}<.view_only scope={@scope} /></:badge>
      <:actions :if={@actions != []}>{render_slot(@actions)}</:actions>
    </.page_header>
    """
  end
end

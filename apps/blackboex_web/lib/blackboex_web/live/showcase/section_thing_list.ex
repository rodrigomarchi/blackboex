defmodule BlackboexWeb.Showcase.Sections.ThingList do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Shared.StartPoints
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Showcase.Helpers

  alias BlackboexWeb.Areas

  @code_0 ~S"""
  <.thing_card list={@list} thing={table}>
    <:preview><.preview_sheet>A picture of what is inside</.preview_sheet></:preview>
    <:subtitle>{table.description}</:subtitle>
    <:menu><.menu_item icon="hero-view-columns-mini" navigate="#">Edit columns</.menu_item></:menu>
    <:footer>12 rows</:footer>
  </.thing_card>
  """

  @code_1 ~S|<.start_points kind={:tables} base="#" />|

  @things [
    %{id: "1", name: "Customers", color: "accent-teal"},
    %{id: "2", name: "Orders", color: "accent-violet"},
    %{id: "3", name: "Tasks", color: "accent-amber"}
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    list = %{
      kind: :tables,
      base: "#",
      area: Areas.get(:tables),
      allowed: %{update: true, delete: true}
    }

    assigns = assign(assigns, code_0: @code_0, code_1: @code_1, list: list, things: @things)

    ~H"""
    <.section_header
      title="Thing List"
      description="The screen of a list of things: BlackboexWeb.Hooks.ThingList has the state, and each thing is a card."
      module="BlackboexWeb.Components.Shared.ThingList"
    />
    <div class="space-y-10">
      <.showcase_block title="Card" code={@code_0}>
        <div class="grid gap-5 md:grid-cols-3">
          <.thing_card
            :for={thing <- @things}
            list={@list}
            thing={thing}
            color={thing.color}
          >
            <:preview>
              <.preview_sheet class="text-2xs">A picture of what is inside</.preview_sheet>
            </:preview>
            <:subtitle>What it is for</:subtitle>
            <:menu>
              <.menu_item icon="hero-view-columns-mini" navigate="#">Edit columns</.menu_item>
            </:menu>
            <:footer>12 rows</:footer>
          </.thing_card>
        </div>
      </.showcase_block>
      <.showcase_block title="Where to start" code={@code_1}>
        <.start_points kind={:tables} base="#" />
      </.showcase_block>
    </div>
    """
  end
end

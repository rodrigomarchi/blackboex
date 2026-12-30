defmodule BlackboexWeb.Showcase.Sections.UpcomingList do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.UpcomingList
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="max-w-xs">
    <.upcoming_list items={[{"Today, 18:00", "in 2 h"}, {"Tomorrow, 09:00", "in 17 h"}]} />
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Upcoming List"
      description="What comes next, in order."
      module="BlackboexWeb.Components.Shared.UpcomingList"
    />
    <div class="space-y-10">
      <.showcase_block title="Next runs" code={@code_0}>
        <div class="max-w-xs">
          <.upcoming_list items={[{"Today, 18:00", "in 2 h"}, {"Tomorrow, 09:00", "in 17 h"}]} />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

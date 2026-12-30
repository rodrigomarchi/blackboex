defmodule BlackboexWeb.Showcase.Sections.DayCalendar do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.DayCalendar
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="max-w-xs">
    <.day_calendar today={~D[2026-01-06]} lit={&(Date.day_of_week(&1) == 1)} class="text-accent-cyan" />
  </div>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Day Calendar"
      description="A calendar of the next weeks with some days lit."
      module="BlackboexWeb.Components.Shared.DayCalendar"
    />
    <div class="space-y-10">
      <.showcase_block title="Mondays" code={@code_0}>
        <div class="max-w-xs">
          <.day_calendar
            today={~D[2026-01-06]}
            lit={&(Date.day_of_week(&1) == 1)}
            class="text-accent-cyan"
          />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

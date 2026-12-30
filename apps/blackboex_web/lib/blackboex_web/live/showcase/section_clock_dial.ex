defmodule BlackboexWeb.Showcase.Sections.ClockDial do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ClockDial
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <div class="flex gap-6">
    <.clock_dial hours={[9]} icon="hero-sun" />
    <.clock_dial hours={Enum.to_list(9..17)} icon="hero-calendar" class="text-accent-cyan" />
    <.clock_dial hours={[8, 20]} icon="hero-clock" class="text-muted-foreground" />
  </div>
  """

  @code_1 ~S"""
  <.week_strip days={[1, 2, 3, 4, 5]} class="text-accent-cyan" />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="Clock Dial"
      description="Hours of the day and days of the week at a glance."
      module="BlackboexWeb.Components.Shared.ClockDial"
    />
    <div class="space-y-10">
      <.showcase_block title="Clock dial" code={@code_0}>
        <div class="flex gap-6">
          <.clock_dial hours={[9]} icon="hero-sun" />
          <.clock_dial hours={Enum.to_list(9..17)} icon="hero-calendar" class="text-accent-cyan" />
          <.clock_dial hours={[8, 20]} icon="hero-clock" class="text-muted-foreground" />
        </div>
      </.showcase_block>

      <.showcase_block title="Week strip" code={@code_1}>
        <.week_strip days={[1, 2, 3, 4, 5]} class="text-accent-cyan" />
      </.showcase_block>
    </div>
    """
  end
end

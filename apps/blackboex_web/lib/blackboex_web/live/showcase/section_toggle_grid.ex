defmodule BlackboexWeb.Showcase.Sections.ToggleGrid do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ToggleGrid
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.toggle_grid
    options={[{1, "Mon"}, {2, "Tue"}, {3, "Wed"}, {4, "Thu"}, {5, "Fri"}, {6, "Sat"}, {0, "Sun"}]}
    selected={[1, 3]}
    event="change"
    field="weekdays"
    cols="7"
  />
  """

  @code_1 ~S"""
  <.toggle_grid
    options={for hour <- 0..11, do: {hour, hour}}
    selected={[9]}
    event="change"
    field="hours"
    cols="12"
    icon="hero-moon-mini"
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, code_1: @code_1)

    ~H"""
    <.section_header
      title="Toggle Grid"
      description="A grid of small values that turn on and off, such as hours or days."
      module="BlackboexWeb.Components.Shared.ToggleGrid"
    />
    <div class="space-y-10">
      <.showcase_block title="Seven columns" code={@code_0}>
        <.toggle_grid
          options={[
            {1, "Mon"},
            {2, "Tue"},
            {3, "Wed"},
            {4, "Thu"},
            {5, "Fri"},
            {6, "Sat"},
            {0, "Sun"}
          ]}
          selected={[1, 3]}
          event="change"
          field="weekdays"
          cols="7"
        />
      </.showcase_block>

      <.showcase_block title="Twelve columns with an icon" code={@code_1}>
        <.toggle_grid
          options={for hour <- 0..11, do: {hour, hour}}
          selected={[9]}
          event="change"
          field="hours"
          cols="12"
          icon="hero-moon-mini"
        />
      </.showcase_block>
    </div>
    """
  end
end

defmodule BlackboexWeb.Showcase.Sections.Charts do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Showcase.Helpers
  import BlackboexWeb.Components.Shared.Charts
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1]

  @bar_data [
    %{label: "Mon", value: 120},
    %{label: "Tue", value: 245},
    %{label: "Wed", value: 180},
    %{label: "Thu", value: 310},
    %{label: "Fri", value: 275},
    %{label: "Sat", value: 90},
    %{label: "Sun", value: 60}
  ]

  @code_bar ~S"""
  <.bar_chart data={[
    %{label: "Mon", value: 120},
    %{label: "Tue", value: 245},
    %{label: "Wed", value: 180},
    %{label: "Thu", value: 310},
    %{label: "Fri", value: 275},
    %{label: "Sat", value: 90},
    %{label: "Sun", value: 60}
  ]} />
  """

  @code_custom ~S"""
  <.bar_chart
    data={@data}
    title="Spent on AI"
    format={&format_cost/1}
    color="var(--color-chart-4)"
    class="h-32"
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns =
      assign(assigns,
        bar_data: @bar_data,
        money: Enum.map(@bar_data, &%{&1 | value: &1.value * 1_000}),
        code_bar: @code_bar,
        code_custom: @code_custom
      )

    ~H"""
    <.section_header
      title="Charts"
      description="A bar for each point, with clean numbers at the side and the value on hover. Plain HTML, without JavaScript."
      module="BlackboexWeb.Components.Shared.Charts"
    />
    <div class="space-y-10">
      <.showcase_block title="Bar Chart" code={@code_bar}>
        <.bar_chart data={@bar_data} />
      </.showcase_block>

      <.showcase_block title="Title, Format, Color and Height" code={@code_custom}>
        <.bar_chart
          data={@money}
          title="Spent on AI"
          format={&format_cost/1}
          color="var(--color-chart-4)"
          class="h-32"
        />
      </.showcase_block>
    </div>
    """
  end
end

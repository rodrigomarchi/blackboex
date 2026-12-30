defmodule BlackboexWeb.Showcase.Sections.MiniBars do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.mini_bars values={[0, 2, 5, 3, 0, 8, 6]} label="Answers in each day" class="text-accent-violet" />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Mini Bars"
      description="A small chart for a card: one bar for each day, without axes. The color is the text color."
      module="BlackboexWeb.Components.Shared.MiniBars"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <div class="space-y-4">
          <.mini_bars
            values={[0, 2, 5, 3, 0, 8, 6]}
            label="Answers in each day"
            class="text-accent-violet"
          />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

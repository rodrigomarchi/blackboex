defmodule BlackboexWeb.Showcase.Sections.MonthNav do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.MonthNav
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.month_nav month={@month} path={@path} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, month: ~D[2026-11-01])

    ~H"""
    <.section_header
      title="Month Nav"
      description="Goes from one month to another. The page reads the month of the address with read_month/1."
      module="BlackboexWeb.Components.Shared.MonthNav"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.month_nav month={@month} path="/showcase/month-nav" />
      </.showcase_block>
    </div>
    """
  end
end

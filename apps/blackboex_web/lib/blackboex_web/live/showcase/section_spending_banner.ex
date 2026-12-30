defmodule BlackboexWeb.Showcase.Sections.SpendingBanner do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.SpendingBanner
  import BlackboexWeb.Showcase.Helpers

  @warnings [
    %{scope: :project, level: :near, spent: 8_500_000, limit: 10_000_000, percent: 85},
    %{scope: :flow, level: :reached, spent: 2_010_000, limit: 2_000_000, percent: 100}
  ]

  @code_0 ~S"""
  <.spending_banner warnings={@spending_warnings} path={@spending_path} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, warnings: @warnings)

    ~H"""
    <.section_header
      title="Spending Banner"
      description="At the top of the pages of a project, when a limit of AI spending is close or reached."
      module="BlackboexWeb.Components.Shared.SpendingBanner"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.spending_banner warnings={@warnings} path="/showcase/spending-banner" />
      </.showcase_block>
    </div>
    """
  end
end

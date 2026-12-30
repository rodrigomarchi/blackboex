defmodule BlackboexWeb.Showcase.Sections.Pager do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.pager page={2} pages={5} path={fn page -> "#page-#{page}" end} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Pager"
      description="Previous and next, under a long list. It is not there when everything fits in one page."
      module="BlackboexWeb.Components.Shared.Pager"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <div class="space-y-4">
          <.pager page={2} pages={5} path={fn page -> "#page-#{page}" end} />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

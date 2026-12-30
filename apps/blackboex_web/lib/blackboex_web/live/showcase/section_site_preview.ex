defmodule BlackboexWeb.Showcase.Sections.SitePreview do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.SitePreview
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.site_preview address="https://shop.example">
    <:corner><.button variant="primary" size="compact">In the corner</.button></:corner>
  </.site_preview>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Site Preview"
      description="The site of somebody else in a small window, to show where something of ours goes."
      module="BlackboexWeb.Components.Shared.SitePreview"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.site_preview address="https://shop.example" class="max-w-sm">
          <:corner><.button variant="primary" size="compact">In the corner</.button></:corner>
        </.site_preview>
      </.showcase_block>
    </div>
    """
  end
end

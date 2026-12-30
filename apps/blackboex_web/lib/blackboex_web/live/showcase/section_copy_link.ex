defmodule BlackboexWeb.Showcase.Sections.CopyLink do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.copy_link url="https://example.com/f/abc" class="max-w-md" />
  <.copy_button url="https://example.com/f/abc" />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Copy Link"
      description="An address to share: read it, copy it with a click, or open it in another tab."
      module="BlackboexWeb.Components.Shared.CopyLink"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <div class="space-y-4">
          <.copy_link url="https://example.com/f/abc" class="max-w-md" />
          <.copy_button url="https://example.com/f/abc" />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

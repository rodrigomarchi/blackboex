defmodule BlackboexWeb.Showcase.Sections.QrCode do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.QrCode
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.qr_code text="https://shop.example" label="Address of the shop" />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="QR Code"
      description="A picture that a phone reads, for a text of at most 230 bytes."
      module="BlackboexWeb.Components.Shared.QrCode"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <.qr_code text="https://shop.example" label="Address of the shop" />
      </.showcase_block>
    </div>
    """
  end
end

defmodule BlackboexWeb.Showcase.Sections.DataView do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.data_view data={%{"customer" => "Ana", "total" => 90, "vip" => true}} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    data = %{
      "customer" => "Ana",
      "total" => 90,
      "vip" => true,
      "items" => [%{"name" => "mug", "price" => 9}, %{"name" => "pen", "price" => 2}]
    }

    assigns = assign(assigns, code_0: @code_0, data: data)

    ~H"""
    <.section_header
      title="Data View"
      description="Data for people to read: a line for each field, in place of raw JSON."
      module="BlackboexWeb.Components.Shared.DataView"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic" code={@code_0}>
        <.data_view data={@data} />
      </.showcase_block>
    </div>
    """
  end
end

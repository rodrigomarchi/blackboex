defmodule BlackboexWeb.Showcase.Sections.HowTo do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.HowTo
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.how_to icon="hero-arrow-path" color="accent-violet" title="In a flow">
    Add the <strong>Table</strong> step to find, add, change or delete rows.
  </.how_to>
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="How To"
      description="One way to use something, with its picture. For the panel Use it of a table or a collection."
      module="BlackboexWeb.Components.Shared.HowTo"
    />
    <div class="space-y-10">
      <.showcase_block title="Basic" code={@code_0}>
        <div class="max-w-96">
          <.how_to icon="hero-arrow-path" color="accent-violet" title="In a flow">
            Add the <strong>Table</strong> step to find, add, change or delete rows.
          </.how_to>
        </div>
      </.showcase_block>
    </div>
    """
  end
end

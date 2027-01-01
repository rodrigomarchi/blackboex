defmodule BlackboexWeb.Showcase.Sections.StatusBar do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Editor.StatusBar
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.status_bar versions={@versions} selected_version={@selected_version} />
  """

  @versions [%{version_number: 3}, %{version_number: 2}, %{version_number: 1}]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, versions: @versions)

    ~H"""
    <.section_header
      title="StatusBar"
      description="The bar under the API editor: the last version, and the old one that is open."
      module="BlackboexWeb.Components.Editor.StatusBar"
    />
    <div class="space-y-10">
      <.showcase_block title="The last version">
        <.status_bar versions={@versions} />
      </.showcase_block>

      <.showcase_block title="An old one is open" code={@code_0}>
        <.status_bar versions={@versions} selected_version={List.last(@versions)} />
      </.showcase_block>
    </div>
    """
  end
end

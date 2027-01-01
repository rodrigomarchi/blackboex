defmodule BlackboexWeb.Showcase.Sections.ViewOnly do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ViewOnly
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.view_only scope={@current_scope} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    viewer = %{project: %{}, organization: %{}, membership: nil, project_membership: nil}
    assigns = assign(assigns, code_0: @code_0, viewer: viewer)

    ~H"""
    <.section_header
      title="View only"
      description="Says that a person can see the project, and change nothing in it."
      module="BlackboexWeb.Components.Shared.ViewOnly"
    />
    <div class="space-y-10">
      <.showcase_block title="For a viewer" code={@code_0}>
        <.view_only scope={@viewer} />
      </.showcase_block>
    </div>
    """
  end
end

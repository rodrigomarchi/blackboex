defmodule BlackboexWeb.Showcase.Sections.SettingsTabs do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.SettingsTabs
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.settings_tabs active={:members} scope={@scope} />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns =
      assign(assigns,
        scope: %{organization: %{slug: "demo"}, project: %{slug: "demo"}},
        code_0: @code_0
      )

    ~H"""
    <.section_header
      title="Settings Tabs"
      description="The pages of the settings of a project."
      module="BlackboexWeb.Components.Shared.SettingsTabs"
    />
    <.showcase_block title="Example" code={@code_0}>
      <.settings_tabs active={:members} scope={@scope} />
    </.showcase_block>
    """
  end
end

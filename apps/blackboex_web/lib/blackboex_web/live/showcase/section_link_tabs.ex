defmodule BlackboexWeb.Showcase.Sections.LinkTabs do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.link_tabs
    active={:design}
    size="sm"
    tabs={[
      %{key: :design, label: "Design", icon: "hero-paint-brush", path: "#"},
      %{key: :answers, label: "Answers", icon: "hero-inbox", path: "#", count: 12}
    ]}
  />
  """

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0)

    ~H"""
    <.section_header
      title="Link Tabs"
      description="Tabs that are pages: each one is a link. For tabs inside a page use underline_tabs."
      module="BlackboexWeb.Components.Shared.LinkTabs"
    />
    <div class="space-y-10">
      <.showcase_block title="Example" code={@code_0}>
        <div class="space-y-4">
          <.link_tabs
            active={:design}
            size="sm"
            tabs={[
              %{key: :design, label: "Design", icon: "hero-paint-brush", path: "#"},
              %{key: :answers, label: "Answers", icon: "hero-inbox", path: "#", count: 12}
            ]}
          />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

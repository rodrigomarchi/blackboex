defmodule BlackboexWeb.Showcase.Sections.FilterTabs do
  @moduledoc false
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.FilterTabs
  import BlackboexWeb.Showcase.Helpers

  @code_0 ~S"""
  <.filter_tabs
    label="Filter by status"
    active="failed"
    filters={[
      %{key: "all", label: "All", icon: "hero-queue-list-mini", icon_class: "text-accent-sky", count: 42, path: "#all"},
      %{key: "failed", label: "Failed", icon: "hero-x-circle-mini", icon_class: "text-accent-red", count: 3, path: "#failed"},
      %{key: "waiting", label: "Waiting", icon: "hero-pause-circle-mini", icon_class: "text-accent-amber", count: 0, path: "#waiting"}
    ]}
  />
  """

  @filters [
    %{
      key: "all",
      label: "All",
      icon: "hero-queue-list-mini",
      icon_class: "text-accent-sky",
      count: 42,
      path: "#all"
    },
    %{
      key: "failed",
      label: "Failed",
      icon: "hero-x-circle-mini",
      icon_class: "text-accent-red",
      count: 3,
      path: "#failed"
    },
    %{
      key: "waiting",
      label: "Waiting",
      icon: "hero-pause-circle-mini",
      icon_class: "text-accent-amber",
      count: 0,
      path: "#waiting"
    }
  ]

  @spec render(map()) :: Phoenix.LiveView.Rendered.t()
  def render(assigns) do
    assigns = assign(assigns, code_0: @code_0, filters: @filters)

    ~H"""
    <.section_header
      title="Filter Tabs"
      description="Filters of a list, each with an icon and how many it has. The address keeps the choice."
      module="BlackboexWeb.Components.Shared.FilterTabs"
    />
    <div class="space-y-10">
      <.showcase_block title="Filters of a list" code={@code_0}>
        <div class="max-w-sm">
          <.filter_tabs label="Filter by status" active="failed" filters={@filters} />
        </div>
      </.showcase_block>
    </div>
    """
  end
end

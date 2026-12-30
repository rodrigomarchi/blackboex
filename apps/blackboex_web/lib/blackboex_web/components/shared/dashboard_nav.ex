defmodule BlackboexWeb.Components.Shared.DashboardNav do
  @moduledoc """
  Tab navigation for dashboard pages.

  Renders a horizontal pill bar with links to each dashboard section
  (Overview, APIs, Flows, AI spending). Each tab uses `<.link navigate=...>`
  so switching tabs unmounts the current LiveView and mounts the target one
  (no parallel queries across tabs).
  """
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.LinkTabs

  attr :active, :atom,
    required: true,
    values: [:overview, :apis, :flows, :spending]

  attr :base_path, :string, required: true

  @tabs [
    %{suffix: "", key: :overview, label: "Overview", icon: "hero-home"},
    %{suffix: "/settings/apis", key: :apis, label: "APIs", icon: "hero-cube"},
    %{suffix: "/settings/flows", key: :flows, label: "Flows", icon: "hero-arrow-path"},
    %{
      suffix: "/settings/spending",
      key: :spending,
      label: "AI spending",
      icon: "hero-currency-dollar"
    }
  ]

  @spec dashboard_nav(map()) :: Phoenix.LiveView.Rendered.t()
  def dashboard_nav(assigns) do
    tabs = for tab <- @tabs, do: Map.put(tab, :path, assigns.base_path <> tab.suffix)
    assigns = assign(assigns, :tabs, tabs)
    ~H|<.link_tabs tabs={@tabs} active={@active} />|
  end
end

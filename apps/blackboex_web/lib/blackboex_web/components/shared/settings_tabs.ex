defmodule BlackboexWeb.Components.Shared.SettingsTabs do
  @moduledoc "The pages of the settings of a project."
  use BlackboexWeb.Component

  import BlackboexWeb.Components.Shared.LinkTabs

  alias BlackboexWeb.Components.Helpers

  @tabs [
    %{key: :general, label: "General", icon: "hero-adjustments-horizontal", path: "/settings"},
    %{key: :members, label: "Members", icon: "hero-user-group", path: "/settings/members"},
    %{key: :api_keys, label: "API Keys", icon: "hero-key", path: "/settings/api-keys"},
    %{key: :env_vars, label: "Env Vars", icon: "hero-variable", path: "/settings/env-vars"},
    %{
      key: :integrations,
      label: "LLM Integrations",
      icon: "hero-cpu-chip",
      path: "/settings/integrations"
    }
  ]

  attr :active, :atom, required: true, values: Enum.map(@tabs, & &1.key)
  attr :scope, :map, required: true

  @spec settings_tabs(map()) :: Phoenix.LiveView.Rendered.t()
  def settings_tabs(assigns) do
    tabs = for tab <- @tabs, do: %{tab | path: Helpers.project_path(assigns.scope, tab.path)}
    assigns = assign(assigns, :tabs, tabs)
    ~H|<.link_tabs tabs={@tabs} active={@active} />|
  end
end

defmodule BlackboexWeb.Components.Shared.LlmNotConfiguredBanner do
  @moduledoc """
  Banner shown in AI-assist surfaces when the project has no Anthropic key
  configured. Deep-links to the LLM Integrations tab of the current project
  when enough context (org slug + project slug) is available.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.UI.AlertBanner

  @doc """
  Renders the banner.

  Passes either `project_url` (a fully resolved path to the integrations
  tab) or — when the URL cannot be resolved (e.g. context is loading) —
  the banner renders copy-only guidance.
  """
  attr :project_url, :string,
    default: nil,
    doc: "Target URL for the 'Configure' button (LLM Integrations tab)."

  attr :message, :string,
    default: "Anthropic API key is not configured for this project.",
    doc: "Main message shown above the CTA."

  @spec llm_not_configured_banner(map()) :: Phoenix.LiveView.Rendered.t()
  def llm_not_configured_banner(assigns) do
    ~H"""
    <.alert_banner
      variant="warning"
      icon="hero-exclamation-triangle"
      data-role="llm-not-configured-banner"
    >
      <p class="font-semibold">{@message}</p>
      <p class="mt-1">
        AI assist (chat, generation, and code editing) is disabled until you
        configure the key in the project <strong>LLM Integrations</strong> tab.
      </p>
      <.link
        :if={@project_url}
        navigate={@project_url}
        class="mt-2 inline-flex items-center gap-1 font-medium underline"
      >
        Configure <.icon name="hero-arrow-right" class="size-4" />
      </.link>
    </.alert_banner>
    """
  end
end

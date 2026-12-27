defmodule Blackboex.LlmIntegrationsFixtures do
  @moduledoc "Test helpers for creating LLM integrations."

  alias Blackboex.LLM
  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.Projects

  @doc """
  Creates an LLM integration. The first one of a project is active.

  ## Options

    * `:project` - project (default: the default project of a new org)
    * `:provider` (default: `"anthropic"`), `:model`, `:base_url`
    * `:name` (default: the name of the provider)
    * `:credentials` - map with string keys (default: an API key)
    * `:options` - map with string keys and values, as the form sends them
  """
  @spec llm_integration_fixture(map()) :: Integration.t()
  def llm_integration_fixture(attrs \\ %{}) do
    project =
      attrs[:project] ||
        Projects.get_default_project(Blackboex.OrganizationsFixtures.org_fixture().id)

    {:ok, integration} =
      LLM.create_integration(project, %{
        "name" => attrs[:name],
        "provider" => attrs[:provider] || "anthropic",
        "model" => attrs[:model] || "claude-sonnet-5-6",
        "base_url" => attrs[:base_url],
        "credentials" => attrs[:credentials] || %{"api_key" => "sk-ant-test-0123456789"},
        "options" => attrs[:options] || %{}
      })

    integration
  end
end

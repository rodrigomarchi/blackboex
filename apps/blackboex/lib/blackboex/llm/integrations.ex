defmodule Blackboex.LLM.Integrations do
  @moduledoc """
  LLM integrations of a project. The active one serves every AI feature of the project.
  """

  alias Blackboex.Audit
  alias Blackboex.LLM.CircuitBreaker
  alias Blackboex.LLM.Integrations.Integration
  alias Blackboex.LLM.Integrations.IntegrationQueries
  alias Blackboex.LLM.Providers
  alias Blackboex.Projects.Project
  alias Blackboex.Repo

  @fields ["name", "model", "base_url", "credentials", "clear", "options"]

  @typedoc "What a screen can show of an integration: secrets are masked or left out."
  @type summary :: %{
          id: Ecto.UUID.t(),
          name: String.t(),
          provider: String.t(),
          provider_name: String.t(),
          model: String.t(),
          base_url: String.t() | nil,
          active: boolean(),
          masked_key: String.t() | nil,
          settings: %{optional(String.t()) => String.t()},
          stored_secrets: [String.t()],
          options: %{optional(String.t()) => String.t()}
        }

  @doc "Lists the integrations of a project without their secrets."
  @spec list(Ecto.UUID.t()) :: [summary()]
  def list(project_id) do
    project_id
    |> IntegrationQueries.for_project()
    |> IntegrationQueries.ordered()
    |> Repo.all()
    |> Enum.map(&summary/1)
  end

  @spec get(Ecto.UUID.t(), String.t()) :: Integration.t() | nil
  def get(project_id, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> project_id |> IntegrationQueries.by_id(id) |> Repo.one()
      :error -> nil
    end
  end

  @spec get_active(Ecto.UUID.t()) :: Integration.t() | nil
  def get_active(project_id), do: project_id |> IntegrationQueries.active() |> Repo.one()

  @spec configured?(Ecto.UUID.t()) :: boolean()
  def configured?(project_id), do: project_id |> IntegrationQueries.active() |> Repo.exists?()

  @doc """
  Creates an integration of a project.

  The first one becomes the active one. Without a name, it gets the name of the provider.
  """
  @spec create(Project.t(), map()) :: {:ok, Integration.t()} | {:error, Ecto.Changeset.t()}
  def create(%Project{} = project, attrs) do
    attrs = attrs |> Map.take(["provider" | @fields]) |> put_default_name(project.id)

    save(
      %Integration{
        project_id: project.id,
        organization_id: project.organization_id,
        active: not configured?(project.id)
      },
      attrs
    )
  end

  # "OpenAI", then "OpenAI 2" for a second integration with the same provider
  defp put_default_name(%{"name" => <<_, _::binary>>} = attrs, _project_id), do: attrs

  defp put_default_name(attrs, project_id) do
    case Providers.get(attrs["provider"]) do
      {:ok, provider} ->
        taken =
          project_id |> IntegrationQueries.for_project() |> Repo.all() |> MapSet.new(& &1.name)

        others = Stream.map(Stream.iterate(2, &(&1 + 1)), &"#{provider.name} #{&1}")

        Map.put(
          attrs,
          "name",
          Enum.find(Stream.concat([provider.name], others), &(&1 not in taken))
        )

      {:error, :unknown_provider} ->
        attrs
    end
  end

  @doc "Updates an integration. Its provider never changes, because the credentials belong to it."
  @spec update(Integration.t(), map()) :: {:ok, Integration.t()} | {:error, Ecto.Changeset.t()}
  def update(%Integration{} = integration, attrs), do: save(integration, Map.take(attrs, @fields))

  defp save(integration, attrs) do
    with {:ok, saved} <- integration |> Integration.changeset(attrs) |> Repo.insert_or_update() do
      changed(saved, "llm_integration.saved")
      {:ok, saved}
    end
  end

  @doc "Makes an integration the one that the project uses."
  @spec activate(Integration.t()) :: {:ok, Integration.t()} | {:error, Ecto.Changeset.t()}
  def activate(%Integration{} = integration) do
    result =
      Repo.transact(fn ->
        integration.project_id
        |> IntegrationQueries.active()
        |> Repo.update_all(set: [active: false])

        # The record may already say active, and the line above has just changed that
        integration
        |> Ecto.Changeset.change()
        |> Ecto.Changeset.force_change(:active, true)
        |> Repo.update()
      end)

    with {:ok, active} <- result do
      changed(active, "llm_integration.activated")
      {:ok, active}
    end
  end

  @spec delete(Integration.t()) :: :ok
  def delete(%Integration{} = integration) do
    {:ok, deleted} = Repo.delete(integration, allow_stale: true)
    changed(deleted, "llm_integration.deleted")
  end

  defp summary(integration) do
    credentials = integration.credentials || %{}

    {provider_name, fields} =
      case Providers.get(integration.provider) do
        {:ok, provider} -> {provider.name, provider.fields}
        {:error, :unknown_provider} -> {integration.provider, []}
      end

    secret =
      Enum.find_value(fields, &(&1.type == :password && credentials[Atom.to_string(&1.name)]))

    %{
      id: integration.id,
      name: integration.name,
      provider: integration.provider,
      provider_name: provider_name,
      model: integration.model,
      base_url: integration.base_url,
      active: integration.active,
      masked_key: secret && mask(secret),
      settings: stored_settings(fields, credentials),
      stored_secrets: stored_secrets(fields, credentials),
      options: integration.options || %{}
    }
  end

  defp stored_settings(fields, credentials) do
    names = for %{type: :text, name: name} <- fields, do: Atom.to_string(name)
    for {name, value} <- credentials, name in names, value != nil, into: %{}, do: {name, value}
  end

  defp stored_secrets(fields, credentials) do
    names = for %{type: type, name: name} <- fields, type != :text, do: Atom.to_string(name)
    Enum.filter(names, &(credentials[&1] != nil))
  end

  defp mask(secret) when byte_size(secret) < 12, do: "••••"
  defp mask(secret), do: String.slice(secret, 0, 6) <> "..." <> String.slice(secret, -4, 4)

  # New settings deserve a new chance: earlier failures may come from the old ones
  defp changed(integration, action) do
    CircuitBreaker.reset({integration.project_id, integration.id})

    Audit.log_async(action, %{
      resource_type: "llm_integration",
      resource_id: integration.id,
      organization_id: integration.organization_id,
      project_id: integration.project_id,
      metadata: %{
        name: integration.name,
        provider: integration.provider,
        model: integration.model
      }
    })

    :ok
  end
end

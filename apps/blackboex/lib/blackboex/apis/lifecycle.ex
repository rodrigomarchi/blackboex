defmodule Blackboex.Apis.Lifecycle do
  @moduledoc """
  Sub-context for API lifecycle transitions: publishing and unpublishing.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.Code
  alias Blackboex.Apis.VersionQueries
  alias Blackboex.Apis.Versions
  alias Blackboex.Audit
  alias Blackboex.Organizations.Organization
  alias Blackboex.Repo

  # ── Public API ──────────────────────────────────────────────

  @doc "Opens the address of the API to other systems, with the code of the last version."
  @spec publish(Api.t(), Organization.t()) ::
          {:ok, Api.t()}
          | {:error, :not_compiled | :org_mismatch | Ecto.Changeset.t()}
  def publish(
        %Api{status: "compiled", organization_id: org_id} = api,
        %Organization{id: org_id}
      ) do
    with {:ok, published} <- update_status(api, "published"),
         {:ok, _version} <-
           Versions.create_version(published, %{
             source: "publish",
             version_label: generate_version_label(published.id),
             compilation_status: "success"
           }) do
      {:ok, Audit.record(published, "api.published")}
    end
  end

  def publish(%Api{status: "compiled"}, %Organization{}), do: {:error, :org_mismatch}
  def publish(%Api{}, _org), do: {:error, :not_compiled}

  @doc "Brings a version back, when it is not the last one, and publishes the API if it is not yet."
  @spec publish_version(Api.t(), Organization.t(), integer(), integer() | nil) ::
          {:ok, Api.t()}
          | {:error, :not_compiled | :org_mismatch | :version_not_found | Code.problem()}
  def publish_version(%Api{} = api, %Organization{} = org, number, user_id \\ nil) do
    case restore(api, number, user_id) do
      {:ok, %Api{status: "published"} = api} -> {:ok, api}
      {:ok, api} -> publish(api, org)
      {:error, reason} -> {:error, reason}
    end
  end

  @spec unpublish(Api.t()) :: {:ok, Api.t()} | {:error, :not_published | Ecto.Changeset.t()}
  def unpublish(%Api{status: "published"} = api) do
    with {:ok, updated_api} <- update_status(api, "compiled") do
      Code.forget(api)
      {:ok, Audit.record(updated_api, "api.unpublished")}
    end
  end

  def unpublish(%Api{}), do: {:error, :not_published}

  # ── Private ─────────────────────────────────────────────────

  defp restore(api, number, user_id) do
    last = api.id |> VersionQueries.latest() |> Repo.one()

    if last && last.version_number == number do
      {:ok, api}
    else
      with {:ok, %{api: api}} <- Code.restore_version(api, number, user_id), do: {:ok, api}
    end
  end

  defp generate_version_label(api_id) do
    today = Date.to_iso8601(Date.utc_today())
    count = count_versions_today(api_id)
    "prod-#{today}.#{String.pad_leading(to_string(count + 1), 2, "0")}"
  end

  defp count_versions_today(api_id) do
    today = Date.utc_today()

    api_id
    |> VersionQueries.count_labeled_today(today)
    |> Repo.aggregate(:count)
  end

  defp update_status(api, status) do
    api |> Api.update_changeset(%{status: status}) |> Repo.update()
  end
end

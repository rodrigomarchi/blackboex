defmodule Blackboex.Apis do
  @moduledoc """
  The Apis context. Manages API endpoints created by users.

  Each API has a virtual filesystem of ApiFiles with revision history.
  ApiVersions represent compiled snapshots referencing specific file revisions.

  This facade delegates to focused sub-contexts:
  - `Apis.Files` — file CRUD and revision tracking
  - `Apis.Code` — saves code: compiles it, checks it and creates a version
  - `Apis.Versions` — version snapshots and diffs
  - `Apis.Lifecycle` — publishing and unpublishing
  - `Apis.Creation` — new APIs: empty, from templates, from generation results
  - `Apis.Keys` — API key management
  - `Apis.Analytics` — invocation logging and metrics
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.ApiQueries
  alias Blackboex.Apis.Code
  alias Blackboex.Audit
  alias Blackboex.Flows
  alias Blackboex.Projects
  alias Blackboex.Repo

  # ── API CRUD (direct in facade) ─────────────────────────────

  defdelegate create_api(attrs), to: Blackboex.Apis.Creation

  @doc "The APIs of a project, by name."
  @spec list_for_project(Ecto.UUID.t()) :: [Api.t()]
  def list_for_project(project_id),
    do: project_id |> ApiQueries.list_for_project() |> Repo.all()

  @spec get_api(Ecto.UUID.t(), Ecto.UUID.t()) :: Api.t() | nil
  def get_api(organization_id, api_id) do
    organization_id |> ApiQueries.by_org_and_id(api_id) |> Repo.one()
  end

  @doc "An API of a project, or `nil`."
  @spec get_project_api(Ecto.UUID.t(), Ecto.UUID.t()) :: Api.t() | nil
  def get_project_api(project_id, api_id) do
    project_id |> ApiQueries.by_project_and_id(api_id) |> Repo.one()
  end

  @spec get_api_by_slug(Ecto.UUID.t(), String.t()) :: Api.t() | nil
  def get_api_by_slug(project_id, slug) do
    project_id |> ApiQueries.by_project_and_slug(slug) |> Repo.one()
  end

  @doc "The API that an address calls, compiled or published."
  @spec get_callable_api_by_path(String.t(), String.t(), String.t()) :: Api.t() | nil
  def get_callable_api_by_path(org_slug, project_slug, api_slug) do
    org_slug
    |> ApiQueries.by_path(project_slug, api_slug)
    |> ApiQueries.callable()
    |> Repo.one()
  end

  @doc "The API of a public page, by the slugs of its address."
  @spec get_public_api_by_path(String.t(), String.t(), String.t()) :: Api.t() | nil
  def get_public_api_by_path(org_slug, project_slug, api_slug) do
    org_slug
    |> ApiQueries.by_path(project_slug, api_slug)
    |> ApiQueries.public()
    |> Repo.one()
  end

  @spec update_api(Api.t(), map()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
  def update_api(%Api{} = api, attrs) do
    changeset = Api.update_changeset(api, attrs)
    result = Repo.update(changeset)

    case changeset.changes do
      %{requires_auth: true} -> access_changed(result, "it needs a key")
      %{requires_auth: false} -> access_changed(result, "anyone")
      _others -> result
    end
  end

  defp access_changed(result, detail),
    do: Audit.record(result, "api.access_changed", detail: detail)

  @doc """
  Moves an API to a different project of the same organization, unless a flow of its project uses
  it.
  """
  @spec move_api(Api.t(), Ecto.UUID.t()) ::
          {:ok, Api.t()} | {:error, Ecto.Changeset.t() | :forbidden | :connected}
  def move_api(%Api{} = api, new_project_id) do
    with :ok <- Projects.ensure_in_org(new_project_id, api.organization_id),
         [] <- Flows.users_of(api.project_id, {"api", api.id}) do
      api
      |> Api.move_project_changeset(%{project_id: new_project_id})
      |> Repo.update()
      |> Audit.record("api.moved")
    else
      [_flow | _more] -> {:error, :connected}
      error -> error
    end
  end

  @spec delete_api(Api.t()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
  def delete_api(%Api{} = api) do
    Code.forget(api)
    api |> Repo.delete() |> Audit.record("api.deleted")
  end

  @doc "Forgets the compiled code. The next call compiles the files as they are."
  defdelegate forget_code(api), to: Blackboex.Apis.Code, as: :forget

  defdelegate save_code(api, files, opts \\ []), to: Blackboex.Apis.Code, as: :save

  # ── Files ───────────────────────────────────────────────────

  defdelegate list_files(api_id), to: Blackboex.Apis.Files
  defdelegate list_files_with_virtual(api), to: Blackboex.Apis.Files
  defdelegate list_source_files(api_id), to: Blackboex.Apis.Files
  defdelegate list_test_files(api_id), to: Blackboex.Apis.Files
  defdelegate get_file(api_id, path), to: Blackboex.Apis.Files
  defdelegate create_file(api, attrs), to: Blackboex.Apis.Files
  defdelegate update_file_content(file, new_content, opts \\ %{}), to: Blackboex.Apis.Files
  defdelegate delete_file(file), to: Blackboex.Apis.Files
  defdelegate upsert_files(api, file_maps, opts \\ %{}), to: Blackboex.Apis.Files
  defdelegate build_file_snapshots(api_id), to: Blackboex.Apis.Files
  defdelegate get_source_for_compilation(api_id), to: Blackboex.Apis.Files
  defdelegate get_tests_for_running(api_id), to: Blackboex.Apis.Files
  defdelegate infer_file_type(path), to: Blackboex.Apis.Files
  defdelegate new_file_path(kind, name), to: Blackboex.Apis.FileNames, as: :new_path
  defdelegate renamed_file_path(path, name), to: Blackboex.Apis.FileNames, as: :renamed_path
  defdelegate new_file_text(path), to: Blackboex.Apis.FileNames, as: :starter

  # ── Versions ────────────────────────────────────────────────

  defdelegate create_version(api, attrs), to: Blackboex.Apis.Versions
  defdelegate list_versions(api_id), to: Blackboex.Apis.Versions
  defdelegate get_version(api_id, version_number), to: Blackboex.Apis.Versions
  defdelegate published_version(api), to: Blackboex.Apis.Versions

  defdelegate restore_version(api, number, user_id \\ nil), to: Blackboex.Apis.Code

  # ── Lifecycle ───────────────────────────────────────────────

  defdelegate publish(api, org), to: Blackboex.Apis.Lifecycle

  defdelegate publish_version(api, org, number, user_id \\ nil),
    to: Blackboex.Apis.Lifecycle

  defdelegate call(api, method, path, params), to: Blackboex.Apis.Invocation
  defdelegate unpublish(api), to: Blackboex.Apis.Lifecycle

  # ── Templates ───────────────────────────────────────────────

  defdelegate create_api_with_files(attrs), to: Blackboex.Apis.Creation
  defdelegate scaffold?(api, files), to: Blackboex.Apis.Creation
  defdelegate create_api_from_template(attrs, template_id), to: Blackboex.Apis.Creation
end

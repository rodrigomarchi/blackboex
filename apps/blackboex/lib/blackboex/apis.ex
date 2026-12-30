defmodule Blackboex.Apis do
  @moduledoc """
  The Apis context. Manages API endpoints created by users.

  Each API has a virtual filesystem of ApiFiles with revision history.
  ApiVersions represent compiled snapshots referencing specific file revisions.

  This facade delegates to focused sub-contexts:
  - `Apis.Files` — file CRUD and revision tracking
  - `Apis.Versions` — version snapshots, diffs, rollbacks
  - `Apis.Lifecycle` — publishing and unpublishing
  - `Apis.Creation` — new APIs: empty, from templates, from generation results
  - `Apis.Keys` — API key management
  - `Apis.Analytics` — invocation logging and metrics
  """

  import Ecto.Query, warn: false

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.ApiQueries
  alias Blackboex.Apis.Registry
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Projects
  alias Blackboex.Repo

  # ── API CRUD (direct in facade) ─────────────────────────────

  defdelegate create_api(attrs), to: Blackboex.Apis.Creation

  @spec list_apis(Ecto.UUID.t()) :: [Api.t()]
  def list_apis(organization_id) do
    organization_id |> ApiQueries.list_for_org() |> Repo.all()
  end

  @spec list_apis_for_project(Ecto.UUID.t()) :: [Api.t()]
  def list_apis_for_project(project_id) do
    project_id |> ApiQueries.list_for_project() |> Repo.all()
  end

  @spec list_for_project(Ecto.UUID.t(), keyword()) :: [Api.t()]
  def list_for_project(project_id, opts \\ []) do
    project_id |> ApiQueries.list_for_project_sorted(opts) |> Repo.all()
  end

  @spec count_apis_for_org(Ecto.UUID.t()) :: non_neg_integer()
  def count_apis_for_org(organization_id) do
    organization_id |> ApiQueries.list_for_org() |> Repo.aggregate(:count)
  end

  @spec count_apis_for_project(Ecto.UUID.t()) :: non_neg_integer()
  def count_apis_for_project(project_id) do
    project_id |> ApiQueries.list_for_project() |> Repo.aggregate(:count)
  end

  @spec get_api(Ecto.UUID.t(), Ecto.UUID.t()) :: Api.t() | nil
  def get_api(organization_id, api_id) do
    organization_id |> ApiQueries.by_org_and_id(api_id) |> Repo.one()
  end

  @spec get_api_by_slug(Ecto.UUID.t(), String.t()) :: Api.t() | nil
  def get_api_by_slug(project_id, slug) do
    project_id |> ApiQueries.by_project_and_slug(slug) |> Repo.one()
  end

  @doc """
  Fetches an API by organization_id and api_id. Returns `nil` when not found or
  the API does not belong to the given organization.
  """
  @spec get_for_org(Ecto.UUID.t(), Ecto.UUID.t()) :: Api.t() | nil
  def get_for_org(org_id, api_id) do
    org_id |> ApiQueries.by_org_and_id_only(api_id) |> Repo.one()
  end

  @doc "The API that a path calls, compiled or published. See `ApiQueries.by_path/1`."
  @spec get_callable_api_by_path([String.t()]) :: Api.t() | nil
  def get_callable_api_by_path(path),
    do: path |> ApiQueries.by_path() |> ApiQueries.callable() |> Repo.one()

  @doc "The API of a public page, by the slugs of its path."
  @spec get_public_api_by_path([String.t()]) :: Api.t() | nil
  def get_public_api_by_path(path),
    do: path |> ApiQueries.by_path() |> ApiQueries.public() |> Repo.one()

  @spec update_api(Api.t(), map()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
  def update_api(%Api{} = api, attrs) do
    api
    |> Api.update_changeset(attrs)
    |> Repo.update()
  end

  @doc """
  Moves an API to a different project within the same organization.

  Validates that `new_project_id` belongs to the same org as the API.
  """
  @spec move_api(Api.t(), Ecto.UUID.t()) ::
          {:ok, Api.t()} | {:error, Ecto.Changeset.t()} | {:error, :forbidden}
  def move_api(%Api{} = api, new_project_id) do
    with :ok <- Projects.ensure_in_org(new_project_id, api.organization_id) do
      api
      |> Api.move_project_changeset(%{project_id: new_project_id})
      |> Repo.update()
    end
  end

  @spec delete_api(Api.t()) :: {:ok, Api.t()} | {:error, Ecto.Changeset.t()}
  def delete_api(%Api{} = api) do
    if api.status == "published" do
      Registry.unregister(api.id)
      Compiler.unload(api)
    end

    Repo.delete(api)
  end

  # ── Files ───────────────────────────────────────────────────

  defdelegate list_files(api_id), to: Blackboex.Apis.Files
  defdelegate list_files_with_virtual(api), to: Blackboex.Apis.Files
  defdelegate list_source_files(api_id), to: Blackboex.Apis.Files
  defdelegate list_test_files(api_id), to: Blackboex.Apis.Files
  defdelegate get_file(api_id, path), to: Blackboex.Apis.Files
  defdelegate get_file!(file_id), to: Blackboex.Apis.Files
  defdelegate create_file(api, attrs), to: Blackboex.Apis.Files
  defdelegate update_file_content(file, new_content, opts \\ %{}), to: Blackboex.Apis.Files
  defdelegate delete_file(file), to: Blackboex.Apis.Files
  defdelegate list_file_revisions(file_id), to: Blackboex.Apis.Files
  defdelegate upsert_files(api, file_maps, opts \\ %{}), to: Blackboex.Apis.Files
  defdelegate build_file_snapshots(api_id), to: Blackboex.Apis.Files
  defdelegate get_source_for_compilation(api_id), to: Blackboex.Apis.Files
  defdelegate get_tests_for_running(api_id), to: Blackboex.Apis.Files
  defdelegate infer_file_type(path), to: Blackboex.Apis.Files

  # ── Versions ────────────────────────────────────────────────

  defdelegate create_version(api, attrs), to: Blackboex.Apis.Versions
  defdelegate list_versions(api_id), to: Blackboex.Apis.Versions
  defdelegate get_version(api_id, version_number), to: Blackboex.Apis.Versions
  defdelegate published_version(api_id), to: Blackboex.Apis.Versions
  defdelegate get_latest_version(api), to: Blackboex.Apis.Versions

  defdelegate rollback_to_version(api, target_version_number, created_by_id \\ nil),
    to: Blackboex.Apis.Versions

  # ── Lifecycle ───────────────────────────────────────────────

  defdelegate publish(api, org), to: Blackboex.Apis.Lifecycle
  defdelegate call(api, method, path, params), to: Blackboex.Apis.Invocation
  defdelegate unpublish(api), to: Blackboex.Apis.Lifecycle

  # ── Templates ───────────────────────────────────────────────

  defdelegate create_api_with_files(attrs), to: Blackboex.Apis.Creation
  defdelegate create_api_from_template(attrs, template_id), to: Blackboex.Apis.Creation

  defdelegate create_api_from_generation(result, organization_id, user_id, name, project_id),
    to: Blackboex.Apis.Creation
end

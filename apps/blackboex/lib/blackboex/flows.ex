defmodule Blackboex.Flows do
  @moduledoc """
  The Flows context. Manages visual workflow flows created by users.

  Each flow stores its graph definition as JSONB (Drawflow export format).
  """

  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.FlowQueries
  alias Blackboex.Flows.Versions
  alias Blackboex.Flows.Webhook
  alias Blackboex.Projects
  alias Blackboex.Repo

  # ── Flow CRUD ──────────────────────────────────────────────

  @spec create_flow(map()) ::
          {:ok, Flow.t()}
          | {:error, Ecto.Changeset.t()}
          | {:error, :forbidden}
  def create_flow(attrs) do
    org_id = attrs[:organization_id] || attrs["organization_id"]
    project_id = attrs[:project_id] || attrs["project_id"]

    with :ok <- Projects.ensure_in_org(project_id, org_id) do
      if org_id do
        create_flow_with_lock(attrs, org_id)
      else
        insert_flow(attrs)
      end
    end
  end

  @spec list_flows(Ecto.UUID.t()) :: [Flow.t()]
  def list_flows(organization_id) do
    organization_id |> FlowQueries.list_for_org() |> Repo.all()
  end

  @spec list_flows_for_project(Ecto.UUID.t()) :: [Flow.t()]
  def list_flows_for_project(project_id) do
    project_id |> FlowQueries.list_for_project() |> Repo.all()
  end

  @spec list_for_project(Ecto.UUID.t(), keyword()) :: [Flow.t()]
  def list_for_project(project_id, opts \\ []) do
    project_id |> FlowQueries.list_for_project_sorted(opts) |> Repo.all()
  end

  @spec list_flows(Ecto.UUID.t(), keyword()) :: [Flow.t()]
  def list_flows(organization_id, opts) do
    query = FlowQueries.list_for_org(organization_id)

    query =
      case Keyword.get(opts, :search) do
        nil -> query
        "" -> query
        term -> FlowQueries.search(query, term)
      end

    Repo.all(query)
  end

  @spec get_flow(Ecto.UUID.t(), Ecto.UUID.t()) :: Flow.t() | nil
  def get_flow(organization_id, flow_id) do
    organization_id |> FlowQueries.by_org_and_id(flow_id) |> Repo.one()
  end

  @doc "`meta` describes the new version, when `attrs` has another definition."
  @spec update_flow(Flow.t(), map(), Versions.meta()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def update_flow(%Flow{} = flow, attrs, meta \\ %{}) do
    flow
    |> Flow.update_changeset(attrs)
    |> Versions.save(meta)
  end

  @doc """
  Moves a Flow to a different project within the same organization.

  Validates that `new_project_id` belongs to the same org as the flow.
  """
  @spec move_flow(Flow.t(), Ecto.UUID.t()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t()} | {:error, :forbidden}
  def move_flow(%Flow{} = flow, new_project_id) do
    with :ok <- Projects.ensure_in_org(new_project_id, flow.organization_id) do
      flow
      |> Flow.move_project_changeset(%{project_id: new_project_id})
      |> Repo.update()
    end
  end

  @doc "Chooses the flow that runs when this one fails. `nil` for none."
  @spec set_error_flow(Flow.t(), Ecto.UUID.t() | nil) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def set_error_flow(%Flow{id: id}, id), do: {:error, :not_found}

  def set_error_flow(%Flow{} = flow, error_flow_id) do
    if error_flow_id == nil or get_flow(flow.organization_id, error_flow_id),
      do: flow |> Ecto.Changeset.change(error_flow_id: error_flow_id) |> Repo.update(),
      else: {:error, :not_found}
  end

  @spec error_flow(Flow.t()) :: Flow.t() | nil
  def error_flow(%Flow{error_flow_id: nil}), do: nil
  def error_flow(%Flow{} = flow), do: get_flow(flow.organization_id, flow.error_flow_id)

  @doc "Changes what the flow does. `meta` describes the new version: who and why."
  @spec update_definition(Flow.t(), map(), Versions.meta()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def update_definition(%Flow{} = flow, definition, meta \\ %{}) do
    flow
    |> Flow.definition_changeset(%{definition: definition})
    |> Versions.save(meta)
  end

  # ── Webhook ────────────────────────────────────────────────

  @doc "Uses the secret that another system gave. The one before stops working at once."
  @spec set_webhook_secret(Flow.t(), String.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def set_webhook_secret(%Flow{} = flow, secret),
    do: flow |> Flow.webhook_secret_changeset(%{webhook_secret: secret}) |> Repo.update()

  @spec new_webhook_secret(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def new_webhook_secret(%Flow{} = flow), do: set_webhook_secret(flow, Webhook.new_secret())

  defdelegate webhook_allowed?(flow, headers, body), to: Webhook, as: :allowed?
  defdelegate webhook_request(method, headers, query), to: Webhook, as: :request

  # ── Versions ───────────────────────────────────────────────

  defdelegate list_versions(flow), to: Versions, as: :list
  defdelegate get_version(flow, number), to: Versions, as: :get
  defdelegate version_number(flow, definition), to: Versions, as: :number_of
  defdelegate restore_version(flow, number, user_id), to: Versions, as: :restore
  defdelegate changes(before, later), to: Blackboex.Flows.Changes, as: :between

  @spec delete_flow(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def delete_flow(%Flow{} = flow) do
    Repo.delete(flow)
  end

  @doc """
  Fetches a Flow by organization_id and flow_id. Returns `nil` when not found or
  the flow does not belong to the given organization.
  """
  @spec get_for_org(Ecto.UUID.t(), Ecto.UUID.t()) :: Flow.t() | nil
  def get_for_org(org_id, flow_id) do
    org_id |> FlowQueries.by_org_and_id_only(flow_id) |> Repo.one()
  end

  @spec get_flow_by_slug(Ecto.UUID.t(), String.t()) :: Flow.t() | nil
  def get_flow_by_slug(organization_id, slug) do
    organization_id |> FlowQueries.by_org_and_slug(slug) |> Repo.one()
  end

  @spec get_flow_by_project_slug(Ecto.UUID.t(), String.t()) :: Flow.t() | nil
  def get_flow_by_project_slug(project_id, slug) do
    project_id |> FlowQueries.by_project_and_slug(slug) |> Repo.one()
  end

  @spec get_flow_by_public_ref(Ecto.UUID.t(), Ecto.UUID.t(), String.t()) :: Flow.t() | nil
  def get_flow_by_public_ref(organization_id, project_id, slug) do
    organization_id
    |> FlowQueries.by_org_project_and_slug(project_id, slug)
    |> Repo.one()
  end

  # ── Input ──────────────────────────────────────────────────

  @doc "The fields that the Start step asks for."
  @spec payload_schema(Flow.t()) :: [map()]
  defdelegate payload_schema(flow), to: Flow

  # ── Activation ─────────────────────────────────────────────

  @spec activate_flow(Flow.t()) :: {:ok, Flow.t()} | {:error, String.t() | Ecto.Changeset.t()}
  def activate_flow(%Flow{} = flow) do
    alias Blackboex.FlowExecutor.{BlackboexFlow, CodeValidator, DefinitionParser}

    definition = flow.definition || %{}

    with :ok <- BlackboexFlow.validate(definition),
         {:ok, parsed} <- DefinitionParser.parse(definition),
         :ok <- CodeValidator.validate_flow(parsed) do
      update_flow(flow, %{status: "active"})
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      {:error, errors} when is_list(errors) -> {:error, format_validation_errors(errors)}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  @spec deactivate_flow(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def deactivate_flow(%Flow{} = flow) do
    update_flow(flow, %{status: "draft"})
  end

  defp format_validation_errors(errors) when is_list(errors) do
    errors
    |> Enum.map_join("; ", fn
      {node_id, field, reason} -> "#{node_id}.#{field}: #{reason}"
      other -> inspect(other)
    end)
  end

  # ── Templates ──────────────────────────────────────────────

  @spec create_flow_from_template(map(), String.t()) ::
          {:ok, Flow.t()}
          | {:error, :template_not_found}
          | {:error, Ecto.Changeset.t()}
  def create_flow_from_template(attrs, template_id) do
    alias Blackboex.Flows.Templates

    case Templates.get(template_id) do
      nil ->
        {:error, :template_not_found}

      template ->
        attrs =
          Map.merge(attrs, %{
            definition: template.definition
          })

        create_flow(attrs)
    end
  end

  # ── Private ────────────────────────────────────────────────

  defp create_flow_with_lock(attrs, org_id) do
    Repo.transact(fn ->
      lock_key = :erlang.phash2({"create_flow", org_id})
      Repo.query!("SELECT pg_advisory_xact_lock($1)", [lock_key])
      insert_flow(attrs)
    end)
  end

  defp insert_flow(attrs) do
    %Flow{}
    |> Flow.changeset(attrs)
    |> Versions.save(%{origin: "created", user_id: attrs[:user_id] || attrs["user_id"]})
  end
end

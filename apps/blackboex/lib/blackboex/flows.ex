defmodule Blackboex.Flows do
  @moduledoc """
  The Flows context. Manages visual workflow flows created by users.

  Each flow stores its graph definition as JSONB (Drawflow export format).
  """

  alias Blackboex.Audit
  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.FlowQueries
  alias Blackboex.Flows.Package
  alias Blackboex.Flows.References
  alias Blackboex.Flows.Templates
  alias Blackboex.Flows.Transfer
  alias Blackboex.Flows.Versions
  alias Blackboex.Flows.Webhook
  alias Blackboex.Flows.WebhookForm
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

  @doc "The flows of a project, by name."
  @spec list_for_project(Ecto.UUID.t()) :: [Flow.t()]
  def list_for_project(project_id),
    do: project_id |> FlowQueries.list_for_project() |> Repo.all()

  @spec get_flow(Ecto.UUID.t(), Ecto.UUID.t()) :: Flow.t() | nil
  def get_flow(organization_id, flow_id) do
    organization_id |> FlowQueries.by_org_and_id(flow_id) |> Repo.one()
  end

  @doc "A flow of a project, or `nil`."
  @spec get_project_flow(Ecto.UUID.t(), Ecto.UUID.t()) :: Flow.t() | nil
  def get_project_flow(project_id, flow_id) do
    project_id |> FlowQueries.by_project_and_id(flow_id) |> Repo.one()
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
  Moves a flow to a different project of the same organization. A flow that uses other things of
  its project, or that another flow uses, would break: `transfer/3` copies it with all of them.
  """
  @spec move_flow(Flow.t(), Ecto.UUID.t()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t() | :forbidden | :connected}
  def move_flow(%Flow{} = flow, new_project_id) do
    with :ok <- Projects.ensure_in_org(new_project_id, flow.organization_id),
         :ok <- alone(flow) do
      flow
      |> Flow.move_project_changeset(%{project_id: new_project_id})
      |> Repo.update()
      |> Audit.record("flow.moved")
    end
  end

  @doc "Chooses the flow that runs when this one fails. `nil` for none."
  @spec set_error_flow(Flow.t(), Ecto.UUID.t() | nil) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t() | :not_found}
  def set_error_flow(%Flow{id: id}, id), do: {:error, :not_found}

  def set_error_flow(%Flow{} = flow, error_flow_id) do
    if error_flow_id == nil or get_project_flow(flow.project_id, error_flow_id),
      do: flow |> Ecto.Changeset.change(error_flow_id: error_flow_id) |> Repo.update(),
      else: {:error, :not_found}
  end

  @doc "How much the AI steps of the flow can cost in a month, in dollars as a person writes them."
  @spec set_ai_limit(Flow.t(), String.t() | nil) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def set_ai_limit(%Flow{} = flow, dollars),
    do: flow |> Flow.ai_limit_changeset(%{ai_limit_micros: dollars}) |> Repo.update()

  @spec error_flow(Flow.t()) :: Flow.t() | nil
  def error_flow(%Flow{error_flow_id: nil}), do: nil
  def error_flow(%Flow{} = flow), do: get_project_flow(flow.project_id, flow.error_flow_id)

  @doc "Changes what the flow does. `meta` describes the new version: who and why."
  @spec update_definition(Flow.t(), map(), Versions.meta()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def update_definition(%Flow{} = flow, definition, meta \\ %{}) do
    flow
    |> Flow.definition_changeset(%{definition: definition})
    |> Versions.save(meta)
  end

  # ── Copies ─────────────────────────────────────────────────

  @doc "What the steps of the flow use from its project."
  @spec references(Flow.t()) :: [References.t()]
  def references(%Flow{definition: definition}), do: References.list(definition)

  @doc "The flows of the project that use something of it."
  @spec users_of(Ecto.UUID.t(), References.t()) :: [Flow.t()]
  def users_of(project_id, {kind, id} = reference) do
    for flow <- list_for_project(project_id),
        reference in references(flow) or (kind == "flow" and flow.error_flow_id == id),
        do: flow
  end

  @doc "Another flow that does the same, in the same project. It is a draft."
  @spec duplicate_flow(Flow.t(), String.t(), integer()) ::
          {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def duplicate_flow(%Flow{} = flow, name, user_id) do
    Repo.transact(fn ->
      attrs =
        flow
        |> Map.take([:description, :definition, :organization_id, :project_id])
        |> Map.merge(%{name: name, user_id: user_id, summary: "Copy of #{flow.name}"})

      with {:ok, copy} <- create_flow(attrs) do
        copy
        |> Ecto.Changeset.change(Map.take(flow, [:error_flow_id, :ai_limit_micros]))
        |> Repo.update()
      end
    end)
  end

  defdelegate pack(flow), to: Package, as: :build
  defdelegate encode_package(package), to: Package, as: :encode
  defdelegate decode_package(content), to: Package, as: :decode
  defdelegate plan_transfer(package, project), to: Transfer, as: :plan
  defdelegate transfer(plan, user_id, from), to: Transfer, as: :run
  defdelegate bring(definition, needs, project, user_id), to: Transfer

  # ── Webhook ────────────────────────────────────────────────

  @doc "Uses the secret that another system gave. The one before stops working at once."
  @spec set_webhook_secret(Flow.t(), String.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def set_webhook_secret(%Flow{} = flow, secret),
    do:
      flow
      |> Flow.webhook_secret_changeset(%{webhook_secret: secret})
      |> Repo.update()
      |> Audit.record("flow.secret_changed")

  @spec new_webhook_secret(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def new_webhook_secret(%Flow{} = flow), do: set_webhook_secret(flow, Webhook.new_secret())

  defdelegate webhook_allowed?(flow, headers, body), to: Webhook, as: :allowed?
  defdelegate webhook_request(method, headers, query), to: Webhook, as: :request

  @doc "The input of the flow from a request with a form, whose files are `%Upload{}`."
  @spec webhook_form(Flow.t(), map()) :: {:ok, map()} | {:error, String.t()}
  defdelegate webhook_form(flow, params), to: WebhookForm, as: :input

  # ── Versions ───────────────────────────────────────────────

  defdelegate list_versions(flow), to: Versions, as: :list
  defdelegate get_version(flow, number), to: Versions, as: :get
  defdelegate version_number(flow, definition), to: Versions, as: :number_of
  defdelegate restore_version(flow, number, user_id), to: Versions, as: :restore
  defdelegate changes(before, later), to: Blackboex.Flows.Changes, as: :between

  @spec delete_flow(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def delete_flow(%Flow{} = flow) do
    flow |> Repo.delete() |> Audit.record("flow.deleted")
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
      flow |> update_flow(%{status: "active"}) |> Audit.record("flow.activated")
    else
      {:error, reason} when is_binary(reason) -> {:error, reason}
      {:error, errors} when is_list(errors) -> {:error, format_validation_errors(errors)}
      {:error, reason} -> {:error, inspect(reason)}
    end
  end

  @spec deactivate_flow(Flow.t()) :: {:ok, Flow.t()} | {:error, Ecto.Changeset.t()}
  def deactivate_flow(%Flow{} = flow) do
    flow |> update_flow(%{status: "draft"}) |> Audit.record("flow.deactivated")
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
          | {:error, :template_not_found | :forbidden | String.t() | Ecto.Changeset.t()}
  def create_flow_from_template(attrs, template_id) do
    case Templates.get(template_id) do
      nil -> {:error, :template_not_found}
      template -> Repo.transact(fn -> create_with_needs(attrs, template) end)
    end
  end

  # ── Private ────────────────────────────────────────────────

  defp create_with_needs(attrs, template) do
    with %{} = project <- Projects.get_project(attrs.organization_id, attrs.project_id),
         {:ok, definition} <-
           Transfer.bring(template.definition, template[:needs], project, attrs[:user_id]) do
      create_flow(Map.put(attrs, :definition, definition))
    else
      nil -> {:error, :forbidden}
      error -> error
    end
  end

  defp alone(flow) do
    if references(flow) == [] and flow.error_flow_id == nil and
         users_of(flow.project_id, {"flow", flow.id}) == [],
       do: :ok,
       else: {:error, :connected}
  end

  defp create_flow_with_lock(attrs, org_id) do
    Repo.transact(fn ->
      lock_key = :erlang.phash2({"create_flow", org_id})
      Repo.query!("SELECT pg_advisory_xact_lock($1)", [lock_key])
      insert_flow(attrs)
    end)
  end

  # `:id` when others already point to it, and `:summary` of its first version
  defp insert_flow(attrs) do
    %Flow{id: attrs[:id]}
    |> Flow.changeset(attrs)
    |> Versions.save(%{
      origin: "created",
      summary: attrs[:summary],
      user_id: attrs[:user_id] || attrs["user_id"]
    })
  end
end

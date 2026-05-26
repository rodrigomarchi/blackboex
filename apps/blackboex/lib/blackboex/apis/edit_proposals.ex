defmodule Blackboex.Apis.EditProposals do
  @moduledoc """
  Sub-context for durable API edit proposal lifecycle.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.ApiEditProposal
  alias Blackboex.Apis.ApiEditProposalQueries
  alias Blackboex.Apis.Files
  alias Blackboex.Apis.Registry
  alias Blackboex.Apis.Versions
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Conversations
  alias Blackboex.Repo

  require Logger

  @type accept_result :: %{
          proposal: ApiEditProposal.t(),
          version: Blackboex.Apis.ApiVersion.t(),
          files: [Blackboex.Apis.ApiFile.t()]
        }

  @safe_api_attrs ~w(
    description
    documentation_md
    example_request
    example_response
    param_schema
  )a

  @spec create_edit_proposal(Api.t(), map()) ::
          {:ok, ApiEditProposal.t()}
          | {:error, Ecto.Changeset.t() | :run_not_found | :run_scope_mismatch}
  def create_edit_proposal(%Api{} = api, attrs) do
    attrs =
      attrs
      |> normalize_proposal_attrs()
      |> Map.merge(%{
        api_id: api.id,
        organization_id: api.organization_id,
        project_id: api.project_id
      })

    with :ok <- ensure_run_scope(api, attrs.run_id) do
      %ApiEditProposal{}
      |> ApiEditProposal.changeset(attrs)
      |> Repo.insert()
    end
  end

  @spec get_edit_proposal(Ecto.UUID.t(), Ecto.UUID.t()) :: ApiEditProposal.t() | nil
  def get_edit_proposal(organization_id, proposal_id) do
    organization_id
    |> ApiEditProposalQueries.by_org_and_id(proposal_id)
    |> Repo.one()
  end

  @spec get_edit_proposal_by_run(Ecto.UUID.t(), Ecto.UUID.t()) :: ApiEditProposal.t() | nil
  def get_edit_proposal_by_run(organization_id, run_id) do
    organization_id
    |> ApiEditProposalQueries.by_org_and_run(run_id)
    |> Repo.one()
  end

  @spec list_pending_edit_proposals(Api.t()) :: [ApiEditProposal.t()]
  def list_pending_edit_proposals(%Api{id: api_id}) do
    api_id
    |> ApiEditProposalQueries.pending_for_api()
    |> Repo.all()
  end

  @spec accept_edit_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, accept_result()}
          | {:error,
             :not_found
             | :forbidden
             | :compilation_failed
             | :runtime_registration_failed
             | {:terminal_state, String.t()}
             | term()}
  def accept_edit_proposal(organization_id, proposal_id, opts \\ %{}) do
    case do_accept_edit_proposal(organization_id, proposal_id, opts) do
      {:ok, result} ->
        {:ok, Map.take(result, [:proposal, :version, :files])}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec reject_edit_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, ApiEditProposal.t()}
          | {:error, :not_found | :forbidden | {:terminal_state, String.t()} | term()}
  def reject_edit_proposal(organization_id, proposal_id, opts \\ %{}) do
    Repo.transaction(fn ->
      with {:ok, proposal} <- fetch_for_resolution(organization_id, proposal_id),
           {:ok, rejected} <- resolve_proposal(proposal, "rejected", opts),
           :ok <- record_resolution_event(rejected, "rejected", nil, opts) do
        rejected
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp fetch_for_resolution(organization_id, proposal_id) do
    proposal =
      proposal_id
      |> ApiEditProposalQueries.by_id_for_update()
      |> Repo.one()

    cond do
      is_nil(proposal) ->
        {:error, :not_found}

      proposal.organization_id != organization_id ->
        {:error, :forbidden}

      proposal.status != "pending" ->
        {:error, {:terminal_state, proposal.status}}

      true ->
        {:ok, proposal}
    end
  end

  defp maybe_update_api(api, attrs) when attrs in [%{}, nil], do: {:ok, api}

  defp maybe_update_api(api, attrs) do
    api
    |> Api.update_changeset(safe_api_attrs(attrs))
    |> Repo.update()
  end

  defp do_accept_edit_proposal(organization_id, proposal_id, opts) do
    Repo.transaction(fn ->
      with {:ok, proposal} <- fetch_for_resolution(organization_id, proposal_id),
           %Api{} = api <- Repo.get(Api, proposal.api_id),
           {:ok, runtime} <- maybe_prepare_runtime_promotion(api, proposal),
           api_attrs = accepted_api_attrs(proposal, runtime),
           {:ok, api} <- maybe_update_api(api, api_attrs),
           {:ok, files} <- upsert_proposed_files(api, proposal, opts),
           {:ok, version} <- create_chat_edit_version(api, proposal, opts),
           {:ok, accepted} <- resolve_proposal(proposal, "accepted", opts),
           :ok <- record_resolution_event(accepted, "accepted", version, opts),
           :ok <- maybe_register_runtime(api, runtime) do
        %{proposal: accepted, version: version, files: files, api: api, runtime: runtime}
      else
        nil -> Repo.rollback(:not_found)
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp accepted_api_attrs(proposal, nil), do: proposal.api_attrs

  defp accepted_api_attrs(proposal, %{schema_attrs: schema_attrs}) do
    proposal.api_attrs
    |> safe_api_attrs()
    |> Map.merge(schema_attrs)
  end

  defp maybe_prepare_runtime_promotion(%Api{status: status} = api, proposal)
       when status in ["compiled", "published"] do
    source_files = source_files_for_accept(api, proposal)

    case source_files do
      [] ->
        {:error, :compilation_failed}

      [_ | _] ->
        compile_runtime_module(api, source_files)
    end
  end

  defp maybe_prepare_runtime_promotion(%Api{}, _proposal), do: {:ok, nil}

  defp compile_runtime_module(%Api{} = api, source_files) do
    runtime_api = %Api{api | id: Ecto.UUID.generate()}

    case CodeGen.compile_files(runtime_api, source_files) do
      {:ok, module} ->
        {:ok,
         %{
           module: module,
           schema_attrs: CodeGen.extract_schema_attrs(module),
           previous_module: current_registered_module(api.id)
         }}

      {:error, reason} ->
        Logger.warning("API edit proposal compilation failed for #{api.id}: #{inspect(reason)}")
        {:error, :compilation_failed}
    end
  end

  defp source_files_for_accept(api, proposal) do
    current =
      api.id
      |> Files.get_source_for_compilation()
      |> Map.new(fn file -> {file.path, %{path: file.path, content: file.content || ""}} end)

    proposed =
      proposal.files
      |> normalize_files()
      |> Enum.filter(&(&1.file_type == "source"))
      |> Map.new(fn file -> {file.path, %{path: file.path, content: file.content || ""}} end)

    current
    |> Map.merge(proposed)
    |> Map.values()
    |> Enum.sort_by(&source_file_sort_key/1)
  end

  defp source_file_sort_key(%{path: "/src/handler.ex"}), do: {0, "/src/handler.ex"}
  defp source_file_sort_key(%{path: path}), do: {1, path}

  defp current_registered_module(api_id) do
    case Registry.lookup(api_id) do
      {:ok, module, _metadata} -> module
      {:error, _reason} -> nil
    end
  end

  defp maybe_register_runtime(_api, nil), do: :ok

  defp maybe_register_runtime(api, %{module: module, previous_module: previous_module}) do
    api = Repo.preload(api, [:organization, :project])

    case register_runtime(api, module) do
      :ok ->
        unload_previous_module(previous_module, module)
        :ok

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp register_runtime(
         %Api{organization: %{slug: org_slug}, project: %{slug: project_slug}} = api,
         module
       ) do
    Registry.register(api.id, module,
      org_slug: org_slug,
      project_slug: project_slug,
      slug: api.slug,
      requires_auth: api.requires_auth,
      visibility: api.visibility
    )
  rescue
    error ->
      Logger.warning(
        "API edit proposal runtime registration failed for #{api.id}: #{inspect(error)}"
      )

      {:error, :runtime_registration_failed}
  catch
    :exit, reason ->
      Logger.warning(
        "API edit proposal runtime registration exited for #{api.id}: #{inspect(reason)}"
      )

      {:error, :runtime_registration_failed}
  end

  defp register_runtime(%Api{organization: %{slug: org_slug}} = api, module) do
    Registry.register(api.id, module,
      org_slug: org_slug,
      slug: api.slug,
      requires_auth: api.requires_auth,
      visibility: api.visibility
    )
  rescue
    error ->
      Logger.warning(
        "API edit proposal runtime registration failed for #{api.id}: #{inspect(error)}"
      )

      {:error, :runtime_registration_failed}
  catch
    :exit, reason ->
      Logger.warning(
        "API edit proposal runtime registration exited for #{api.id}: #{inspect(reason)}"
      )

      {:error, :runtime_registration_failed}
  end

  defp register_runtime(api, _module) do
    Logger.warning("API edit proposal runtime registration missing scope for #{api.id}")
    {:error, :runtime_registration_failed}
  end

  defp unload_previous_module(nil, _module), do: :ok
  defp unload_previous_module(module, module), do: :ok

  defp unload_previous_module(previous_module, _module) when is_atom(previous_module) do
    Compiler.unload(previous_module)
  end

  defp upsert_proposed_files(api, proposal, opts) do
    Files.upsert_files(api, normalize_files(proposal.files), %{
      source: "chat_edit",
      message: proposal.summary,
      created_by_id: resolved_by_id(proposal, opts)
    })
  end

  defp create_chat_edit_version(api, proposal, opts) do
    Versions.create_version(api, %{
      source: "chat_edit",
      prompt: proposal.summary,
      compilation_status: compilation_status(proposal.validation_metadata),
      created_by_id: resolved_by_id(proposal, opts)
    })
  end

  defp resolve_proposal(proposal, status, opts) do
    proposal
    |> ApiEditProposal.resolve_changeset(status, resolved_by_id(proposal, opts))
    |> Repo.update()
  end

  defp resolved_by_id(proposal, opts) do
    opts[:user_id] || opts["user_id"] || proposal.created_by_id
  end

  defp record_resolution_event(%ApiEditProposal{run_id: nil}, _status, _version, _opts), do: :ok

  defp record_resolution_event(%ApiEditProposal{} = proposal, status, version, opts) do
    content = "proposal_#{status}"

    metadata =
      %{
        "proposal_id" => proposal.id,
        "status" => status,
        "api_id" => proposal.api_id,
        "project_id" => proposal.project_id,
        "organization_id" => proposal.organization_id,
        "user_id" => resolved_by_id(proposal, opts)
      }
      |> maybe_put("version_id", version && version.id)

    case Conversations.get_run(proposal.run_id) do
      %{conversation_id: conversation_id} ->
        case Conversations.append_event(%{
               run_id: proposal.run_id,
               conversation_id: conversation_id,
               event_type: "status_change",
               content: content,
               metadata: metadata
             }) do
          {:ok, _event} -> :ok
          {:error, reason} -> {:error, reason}
        end

      nil ->
        {:error, :run_not_found}
    end
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp normalize_files(files) do
    Enum.map(files, fn file ->
      path = file[:path] || file["path"]

      %{
        path: path,
        content: file[:content] || file["content"] || "",
        file_type: file[:file_type] || file["file_type"] || Files.infer_file_type(path)
      }
    end)
  end

  defp compilation_status(%{"compilation" => "pass"}), do: "success"
  defp compilation_status(%{compilation: "pass"}), do: "success"
  defp compilation_status(%{"compilation" => "fail"}), do: "error"
  defp compilation_status(%{compilation: "fail"}), do: "error"
  defp compilation_status(_validation_metadata), do: "pending"

  defp normalize_proposal_attrs(attrs) do
    attrs = Map.new(attrs)

    %{
      run_id: get_attr(attrs, :run_id),
      created_by_id: get_attr(attrs, :created_by_id),
      status: get_attr(attrs, :status) || "pending",
      files: get_attr(attrs, :files),
      api_attrs: safe_api_attrs(get_attr(attrs, :api_attrs) || %{}),
      summary: get_attr(attrs, :summary),
      validation_metadata: get_attr(attrs, :validation_metadata) || %{}
    }
  end

  defp ensure_run_scope(_api, nil), do: :ok

  defp ensure_run_scope(api, run_id) do
    case Conversations.get_run(run_id) do
      nil ->
        {:error, :run_not_found}

      %{api_id: api_id, organization_id: org_id, project_id: project_id}
      when api_id == api.id and org_id == api.organization_id and project_id == api.project_id ->
        :ok

      _run ->
        {:error, :run_scope_mismatch}
    end
  end

  defp safe_api_attrs(attrs) when is_map(attrs) do
    Enum.reduce(@safe_api_attrs, %{}, fn key, acc ->
      case fetch_attr(attrs, key) do
        {:ok, value} -> Map.put(acc, key, value)
        :error -> acc
      end
    end)
  end

  defp safe_api_attrs(_attrs), do: %{}

  defp get_attr(attrs, key) do
    case fetch_attr(attrs, key) do
      {:ok, value} -> value
      :error -> nil
    end
  end

  defp fetch_attr(attrs, key) do
    case Map.fetch(attrs, key) do
      {:ok, value} -> {:ok, value}
      :error -> Map.fetch(attrs, Atom.to_string(key))
    end
  end
end

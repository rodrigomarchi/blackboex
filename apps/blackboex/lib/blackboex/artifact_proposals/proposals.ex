defmodule Blackboex.ArtifactProposals.Proposals do
  @moduledoc """
  Sub-context implementing the artifact proposal state machine and application.

  External callers use `Blackboex.ArtifactProposals` (the facade). Query
  composition lives in `ArtifactProposalQueries`.
  """

  require Logger

  alias Blackboex.AgentConversations
  alias Blackboex.AgentConversations.AgentRun
  alias Blackboex.Apis
  alias Blackboex.Apis.Api
  alias Blackboex.Apis.Registry
  alias Blackboex.ArtifactProposals.ArtifactProposal
  alias Blackboex.ArtifactProposals.ArtifactProposalQueries
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Pages
  alias Blackboex.Pages.Page
  alias Blackboex.Playgrounds
  alias Blackboex.Playgrounds.Playground
  alias Blackboex.Repo

  @safe_api_attrs ~w(
    description
    documentation_md
    example_request
    example_response
    param_schema
  )a

  @subject_types [:api, :flow, :page, :playground]

  @type subject :: Api.t() | Flow.t() | Page.t() | Playground.t()
  @type proposal_error ::
          :not_found
          | :forbidden
          | :run_not_found
          | :run_scope_mismatch
          | :compilation_failed
          | :runtime_registration_failed
          | {:terminal_state, String.t()}
          | Ecto.Changeset.t()
          | term()

  @spec create_proposal(subject(), map()) ::
          {:ok, ArtifactProposal.t()}
          | {:error, Ecto.Changeset.t() | :run_not_found | :run_scope_mismatch}
  def create_proposal(subject, attrs) do
    meta = subject_meta(subject)

    attrs =
      attrs
      |> normalize_create_attrs()
      |> Map.update!(:payload, &normalize_payload(meta.type, &1))
      |> Map.merge(%{
        subject_type: meta.type,
        organization_id: meta.organization_id,
        project_id: meta.project_id
      })
      |> put_subject_fk(meta.type, meta.id)

    with :ok <- ensure_run_scope(meta, attrs.run_id) do
      %ArtifactProposal{}
      |> ArtifactProposal.changeset(attrs)
      |> Repo.insert()
    end
  end

  @spec get_proposal(Ecto.UUID.t(), Ecto.UUID.t()) :: ArtifactProposal.t() | nil
  def get_proposal(organization_id, proposal_id) do
    organization_id
    |> ArtifactProposalQueries.by_org_and_id(proposal_id)
    |> Repo.one()
  end

  @spec get_proposal_by_run(Ecto.UUID.t(), Ecto.UUID.t()) :: ArtifactProposal.t() | nil
  def get_proposal_by_run(organization_id, run_id) do
    organization_id
    |> ArtifactProposalQueries.by_org_and_run(run_id)
    |> Repo.one()
  end

  @spec list_pending_proposals(subject()) :: [ArtifactProposal.t()]
  def list_pending_proposals(subject) do
    meta = subject_meta(subject)

    meta.type
    |> ArtifactProposalQueries.pending_for_subject(meta.id)
    |> Repo.all()
  end

  @spec update_proposal_payload(Ecto.UUID.t(), Ecto.UUID.t(), map(), map()) ::
          {:ok, ArtifactProposal.t()}
          | {:error, :not_found | :forbidden | {:terminal_state, String.t()} | Ecto.Changeset.t()}
  def update_proposal_payload(organization_id, proposal_id, payload, opts \\ %{}) do
    Repo.transaction(fn ->
      with {:ok, proposal} <- fetch_for_resolution(organization_id, proposal_id),
           {:ok, updated} <- update_payload(proposal, payload),
           :ok <- record_resolution_event(updated, "edited", nil, opts) do
        updated
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @spec accept_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, map()} | {:error, proposal_error()}
  def accept_proposal(organization_id, proposal_id, opts \\ %{}) do
    Repo.transaction(fn ->
      with {:ok, proposal} <- fetch_for_resolution(organization_id, proposal_id),
           {:ok, apply_result} <- apply_pending_proposal(proposal, opts),
           {:ok, accepted} <- resolve_proposal(proposal, "accepted", opts),
           :ok <-
             record_resolution_event(accepted, "accepted", Map.get(apply_result, :version), opts) do
        Map.put(apply_result, :proposal, accepted)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @spec reject_proposal(Ecto.UUID.t(), Ecto.UUID.t(), map()) ::
          {:ok, ArtifactProposal.t()} | {:error, proposal_error()}
  def reject_proposal(organization_id, proposal_id, opts \\ %{}) do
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
      |> ArtifactProposalQueries.by_id_for_update()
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

  defp update_payload(proposal, payload) do
    proposal
    |> ArtifactProposal.payload_changeset(normalize_payload(proposal.subject_type, payload))
    |> Repo.update()
  end

  defp apply_pending_proposal(%ArtifactProposal{subject_type: :api} = proposal, opts) do
    with %Api{} = api <- Apis.get_api(proposal.organization_id, proposal.api_id),
         {:ok, runtime} <- maybe_prepare_runtime_promotion(api, proposal),
         {:ok, api} <- maybe_update_api(api, accepted_api_attrs(proposal, runtime)),
         {:ok, files} <- upsert_proposed_files(api, proposal, opts),
         {:ok, version} <- create_chat_edit_version(api, proposal, opts),
         :ok <- maybe_register_runtime(api, runtime) do
      {:ok, %{api: api, files: files, version: version}}
    else
      nil -> {:error, :not_found}
      {:error, reason} -> {:error, reason}
    end
  end

  defp apply_pending_proposal(%ArtifactProposal{subject_type: :flow} = proposal, _opts) do
    definition = payload_value(proposal, "definition")

    case Flows.get_flow(proposal.organization_id, proposal.flow_id) do
      nil ->
        {:error, :not_found}

      %Flow{} = flow ->
        case Flows.record_ai_edit(flow, definition, %{
               organization: %{id: proposal.organization_id}
             }) do
          {:ok, updated} -> {:ok, %{flow: updated}}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  defp apply_pending_proposal(%ArtifactProposal{subject_type: :page} = proposal, _opts) do
    content = payload_value(proposal, "content")

    case Pages.get_page(proposal.project_id, proposal.page_id) do
      nil ->
        {:error, :not_found}

      %Page{} = page ->
        case Pages.record_ai_edit(page, content, %{organization: %{id: proposal.organization_id}}) do
          {:ok, updated} -> {:ok, %{page: updated}}
          {:error, reason} -> {:error, reason}
        end
    end
  end

  defp apply_pending_proposal(%ArtifactProposal{subject_type: :playground} = proposal, _opts) do
    code = payload_value(proposal, "code")

    case Playgrounds.get_playground(proposal.project_id, proposal.playground_id) do
      nil ->
        {:error, :not_found}

      %Playground{} = playground ->
        code_before = payload_value(proposal, "code_before") || playground.code || ""

        case Playgrounds.record_ai_edit(playground, code, code_before) do
          {:ok, %{playground: updated, snapshot: snapshot}} ->
            {:ok, %{playground: updated, snapshot: snapshot}}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  # ── API apply helpers ─────────────────────────────────────

  defp maybe_update_api(api, attrs) when attrs in [%{}, nil], do: {:ok, api}

  defp maybe_update_api(api, attrs) do
    update_attrs = accepted_update_attrs(attrs)

    if update_attrs == %{} do
      {:ok, api}
    else
      Apis.update_api(api, update_attrs)
    end
  end

  defp accepted_api_attrs(proposal, nil), do: api_attrs(proposal)

  defp accepted_api_attrs(proposal, %{schema_attrs: schema_attrs, status: status}) do
    proposal
    |> api_attrs()
    |> safe_api_attrs()
    |> Map.merge(schema_attrs)
    |> Map.put(:status, status)
  end

  defp accepted_update_attrs(attrs) when is_map(attrs) do
    attrs
    |> safe_api_attrs()
    |> maybe_put_runtime_status(attrs)
  end

  defp accepted_update_attrs(_attrs), do: %{}

  defp maybe_put_runtime_status(safe_attrs, attrs) do
    case fetch_attr(attrs, :status) do
      {:ok, status} when status in ["compiled", "published"] ->
        Map.put(safe_attrs, :status, status)

      _other ->
        safe_attrs
    end
  end

  defp maybe_prepare_runtime_promotion(%Api{status: status} = api, proposal)
       when status in ["draft", "compiled", "published"] do
    source_files = source_files_for_accept(api, proposal)

    case source_files do
      [] -> {:error, :compilation_failed}
      [_ | _] -> compile_runtime_module(api, source_files)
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
           status: accepted_runtime_status(api),
           previous_module: current_registered_module(api.id)
         }}

      {:error, reason} ->
        Logger.warning(
          "Artifact proposal compilation failed for API #{api.id}: #{inspect(reason)}"
        )

        {:error, :compilation_failed}
    end
  end

  defp accepted_runtime_status(%Api{status: "published"}), do: "published"
  defp accepted_runtime_status(%Api{}), do: "compiled"

  defp source_files_for_accept(api, proposal) do
    current =
      api.id
      |> Apis.get_source_for_compilation()
      |> Map.new(fn file -> {file.path, %{path: file.path, content: file.content || ""}} end)

    proposed =
      proposal
      |> api_files()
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
      Logger.warning("Artifact proposal runtime registration failed: #{inspect(error)}")
      {:error, :runtime_registration_failed}
  catch
    :exit, reason ->
      Logger.warning("Artifact proposal runtime registration exited: #{inspect(reason)}")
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
      Logger.warning("Artifact proposal runtime registration failed: #{inspect(error)}")
      {:error, :runtime_registration_failed}
  catch
    :exit, reason ->
      Logger.warning("Artifact proposal runtime registration exited: #{inspect(reason)}")
      {:error, :runtime_registration_failed}
  end

  defp register_runtime(api, _module) do
    Logger.warning("Artifact proposal runtime registration missing scope for API #{api.id}")
    {:error, :runtime_registration_failed}
  end

  defp unload_previous_module(nil, _module), do: :ok
  defp unload_previous_module(module, module), do: :ok

  defp unload_previous_module(previous_module, _module) when is_atom(previous_module) do
    Compiler.unload(previous_module)
  end

  defp upsert_proposed_files(api, proposal, opts) do
    Apis.upsert_files(api, api_files(proposal), %{
      source: "chat_edit",
      message: proposal.summary,
      created_by_id: resolved_by_id(proposal, opts)
    })
  end

  defp create_chat_edit_version(api, proposal, opts) do
    Apis.create_version(api, %{
      source: "chat_edit",
      prompt: proposal.summary,
      compilation_status: compilation_status(proposal.validation_metadata),
      created_by_id: resolved_by_id(proposal, opts)
    })
  end

  # ── state + event helpers ──────────────────────────────────

  defp resolve_proposal(proposal, status, opts) do
    proposal
    |> ArtifactProposal.resolve_changeset(status, resolved_by_id(proposal, opts))
    |> Repo.update()
  end

  defp resolved_by_id(proposal, opts) do
    opts[:user_id] || opts["user_id"] || proposal.created_by_id
  end

  defp record_resolution_event(%ArtifactProposal{run_id: nil}, _status, _version, _opts), do: :ok

  defp record_resolution_event(%ArtifactProposal{} = proposal, status, version, opts) do
    metadata =
      %{
        "proposal_id" => proposal.id,
        "status" => status,
        "subject_type" => to_string(proposal.subject_type),
        "subject_id" => proposal.subject_id,
        "project_id" => proposal.project_id,
        "organization_id" => proposal.organization_id,
        "user_id" => resolved_by_id(proposal, opts)
      }
      |> maybe_put("version_id", version && version.id)

    case AgentConversations.get_run(proposal.run_id) do
      %AgentRun{} = run ->
        case AgentConversations.append_event(run, %{
               event_type: :status_change,
               content: "proposal_#{status}",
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

  # ── attrs/payload normalization ─────────────────────────────

  defp normalize_create_attrs(attrs) do
    attrs = Map.new(attrs)

    %{
      run_id: get_attr(attrs, :run_id),
      created_by_id: get_attr(attrs, :created_by_id),
      status: get_attr(attrs, :status) || "pending",
      summary: get_attr(attrs, :summary),
      payload: get_attr(attrs, :payload) || %{},
      validation_metadata: get_attr(attrs, :validation_metadata) || %{}
    }
  end

  defp normalize_payload(:api, payload), do: normalize_api_payload(payload)
  defp normalize_payload("api", payload), do: normalize_api_payload(payload)
  defp normalize_payload(_type, payload) when is_map(payload), do: stringify_map(payload)

  defp normalize_api_payload(payload) when is_map(payload) do
    %{}
    |> Map.put(
      "files",
      normalize_payload_files(Map.get(payload, :files) || payload["files"] || [])
    )
    |> maybe_put(
      "api_attrs",
      safe_api_attrs(Map.get(payload, :api_attrs) || payload["api_attrs"] || %{})
    )
  end

  defp stringify_map(map) when is_map(map) do
    Map.new(map, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), stringify_value(value)}
      {key, value} -> {key, stringify_value(value)}
    end)
  end

  defp stringify_value(value) when is_map(value), do: stringify_map(value)
  defp stringify_value(value) when is_list(value), do: Enum.map(value, &stringify_value/1)
  defp stringify_value(value), do: value

  defp api_files(proposal), do: normalize_files(payload_value(proposal, "files") || [])

  defp api_attrs(proposal), do: safe_api_attrs(payload_value(proposal, "api_attrs") || %{})

  defp normalize_payload_files(files) when is_list(files) do
    Enum.map(files, fn file ->
      path = file[:path] || file["path"]

      %{
        "path" => path,
        "content" => file[:content] || file["content"] || "",
        "file_type" => file[:file_type] || file["file_type"] || infer_file_type(path)
      }
    end)
  end

  defp normalize_payload_files(_files), do: []

  defp normalize_files(files) when is_list(files) do
    Enum.map(files, fn file ->
      path = file[:path] || file["path"]

      %{
        path: path,
        content: file[:content] || file["content"] || "",
        file_type: file[:file_type] || file["file_type"] || infer_file_type(path)
      }
    end)
  end

  defp normalize_files(_files), do: []

  defp infer_file_type(path) when is_binary(path) do
    cond do
      String.starts_with?(path, "/test") -> "test"
      String.ends_with?(path, ".md") -> "doc"
      true -> "source"
    end
  end

  defp infer_file_type(_path), do: "source"

  defp safe_api_attrs(attrs) when is_map(attrs) do
    Enum.reduce(@safe_api_attrs, %{}, fn key, acc ->
      case fetch_attr(attrs, key) do
        {:ok, value} -> Map.put(acc, key, value)
        :error -> acc
      end
    end)
  end

  defp safe_api_attrs(_attrs), do: %{}

  defp payload_value(%ArtifactProposal{payload: payload}, key) do
    Map.get(payload, key) || Map.get(payload, payload_atom_key(key))
  end

  defp payload_atom_key("api_attrs"), do: :api_attrs
  defp payload_atom_key("code_before"), do: :code_before
  defp payload_atom_key("code"), do: :code
  defp payload_atom_key("content"), do: :content
  defp payload_atom_key("definition"), do: :definition
  defp payload_atom_key("files"), do: :files
  defp payload_atom_key(_key), do: nil

  defp compilation_status(%{"compilation" => "pass"}), do: "success"
  defp compilation_status(%{compilation: "pass"}), do: "success"
  defp compilation_status(%{"compilation" => "fail"}), do: "error"
  defp compilation_status(%{compilation: "fail"}), do: "error"
  defp compilation_status(_validation_metadata), do: "pending"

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

  # ── subject helpers ────────────────────────────────────────

  defp subject_meta(%Api{} = api) do
    %{type: :api, id: api.id, organization_id: api.organization_id, project_id: api.project_id}
  end

  defp subject_meta(%Flow{} = flow) do
    %{
      type: :flow,
      id: flow.id,
      organization_id: flow.organization_id,
      project_id: flow.project_id
    }
  end

  defp subject_meta(%Page{} = page) do
    %{
      type: :page,
      id: page.id,
      organization_id: page.organization_id,
      project_id: page.project_id
    }
  end

  defp subject_meta(%Playground{} = playground) do
    %{
      type: :playground,
      id: playground.id,
      organization_id: playground.organization_id,
      project_id: playground.project_id
    }
  end

  defp put_subject_fk(attrs, :api, id), do: Map.put(attrs, :api_id, id)
  defp put_subject_fk(attrs, :flow, id), do: Map.put(attrs, :flow_id, id)
  defp put_subject_fk(attrs, :page, id), do: Map.put(attrs, :page_id, id)
  defp put_subject_fk(attrs, :playground, id), do: Map.put(attrs, :playground_id, id)

  defp ensure_run_scope(_meta, nil), do: :ok

  defp ensure_run_scope(%{type: type} = meta, run_id) when type in @subject_types do
    case AgentConversations.get_run(run_id) do
      nil ->
        {:error, :run_not_found}

      %{
        subject_type: ^type,
        subject_id: subject_id,
        organization_id: org_id,
        project_id: project_id
      }
      when subject_id == meta.id and org_id == meta.organization_id and
             project_id == meta.project_id ->
        :ok

      _run ->
        {:error, :run_scope_mismatch}
    end
  end
end

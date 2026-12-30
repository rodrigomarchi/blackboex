defmodule Blackboex.Flows.Transfer do
  @moduledoc """
  Puts a package (`Blackboex.Flows.Package`) in a project.

  First a plan: what is new there, what changes, and what is missing. Then exactly that, or
  nothing. What has the same slug in the project is the same thing, so to send a flow again
  updates the one that is there.

  It never takes anything from the project: a table only gets columns, and a flow that changes gets
  a new version. Its name, its schedules and its pages stay as they are.
  """

  alias Blackboex.Apis
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Flows
  alias Blackboex.Flows.Changes
  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.Package
  alias Blackboex.Flows.References
  alias Blackboex.Knowledge
  alias Blackboex.LLM
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Projects.Project
  alias Blackboex.Repo
  alias Blackboex.Tables

  @type item :: %{
          kind: References.kind(),
          entry: struct(),
          record: struct() | nil,
          action: :create | :update | :same | :conflict,
          changes: term()
        }
  @type missing :: %{
          env: [String.t()],
          ai: boolean(),
          steps: [%{flow: String.t(), step: String.t()}]
        }
  @type t :: %__MODULE__{
          package: Package.t(),
          project: Project.t(),
          items: [item()],
          missing: missing()
        }

  defstruct [:package, :project, :items, :missing]

  # ── Plan ─────────────────────────────────────────────────────

  @doc """
  The `changes` of an item that is already there: of a flow, `Changes.t()`; of an API, the files
  as fields of a step; of a table, the new columns, or why it does not fit.
  """
  @spec plan(Package.t(), Project.t()) :: t()
  def plan(%Package{} = package, %Project{} = project) do
    env = ProjectEnvVars.load_runtime_map(project.id)

    items =
      plan_flows(package.flows, project, env) ++
        Enum.map(package.apis, &plan_api(&1, Apis.get_api_by_slug(project.id, &1.slug), env)) ++
        Enum.map(package.tables, &plan_table(&1, Tables.get_by_slug(project.id, &1.slug))) ++
        Enum.map(
          package.collections,
          &item("knowledge", &1, Knowledge.get_by_slug(project.id, &1.slug), nil)
        )

    %__MODULE__{
      package: package,
      project: project,
      items: items,
      missing: %{
        env: Package.env_names(package) -- Map.keys(env),
        ai: with_ai?(package) and not LLM.configured?(project.id),
        steps:
          for(
            flow <- package.flows,
            step <- References.empty_steps(resolve(flow.definition, slugs(items))),
            do: %{flow: flow.name, step: step}
          )
      }
    }
  end

  defp plan_flows(entries, project, env) do
    there = for entry <- entries, flow = flow_by_slug(project, entry.slug), do: flow
    packed = there |> Package.pack_flows(env) |> Map.new(&{&1.slug, &1})
    records = Map.new(there, &{&1.slug, &1})

    for entry <- entries do
      before = packed[entry.slug]
      changes = before && Changes.between(before.definition, entry.definition)

      changed? =
        before != nil and
          (changes != %{steps: [], connections: [], moved: 0} or
             before.error_flow != entry.error_flow)

      item("flow", entry, records[entry.slug], if(changed?, do: changes))
    end
  end

  defp flow_by_slug(project, slug),
    do: Flows.get_flow_by_public_ref(project.organization_id, project.id, slug)

  defp plan_api(entry, nil, _env), do: item("api", entry, nil, nil)

  defp plan_api(entry, api, env) do
    changes = Changes.fields(api_texts(Package.pack_api(api, env)), api_texts(entry))
    item("api", entry, api, if(changes != [], do: changes))
  end

  defp api_texts(api) do
    api.files
    |> Map.new(&{&1.path, &1.content})
    |> Map.merge(%{
      "method" => api.method,
      "param_schema" => api.param_schema,
      "example_request" => api.example_request,
      "example_response" => api.example_response
    })
  end

  defp plan_table(entry, nil), do: item("table", entry, nil, nil)

  defp plan_table(entry, table) do
    there = Map.new(table.columns, &{&1.name, &1})

    conflicts =
      for %{name: name, type: type} <- entry.columns,
          %{type: other} <- [there[name]],
          other != type,
          do: %{column: name, type: other, needs: type}

    added = Enum.reject(entry.columns, &is_map_key(there, &1.name))

    options =
      for %{name: name, options: options} <- entry.columns,
          %{options: known} <- [there[name]],
          options -- known != [],
          do: %{name: name, options: options -- known}

    cond do
      conflicts != [] ->
        %{item("table", entry, table, conflicts) | action: :conflict}

      added != [] or options != [] ->
        item("table", entry, table, %{columns: added, options: options})

      true ->
        item("table", entry, table, nil)
    end
  end

  defp item(kind, entry, record, changes) do
    action =
      cond do
        record == nil -> :create
        changes == nil -> :same
        true -> :update
      end

    %{kind: kind, entry: entry, record: record, action: action, changes: changes}
  end

  defp with_ai?(package) do
    Enum.any?(package.flows, fn flow ->
      Enum.any?(flow.definition["nodes"] || [], &(&1["type"] == "ai"))
    end)
  end

  defp slugs(items), do: Map.new(items, &{{&1.kind, &1.entry.slug}, &1.entry.slug})

  # ── Write ────────────────────────────────────────────────────

  @doc """
  Does what the plan says and gives the main flow. `from` says where it comes from, for the
  history of each flow. A text says why nothing was done.
  """
  @spec run(t(), integer() | nil, String.t()) ::
          {:ok, Flow.t()} | {:error, :changed | String.t()}
  def run(%__MODULE__{} = plan, user_id, from) do
    result =
      Repo.transact(fn ->
        cond do
          # What the person saw is what they get
          plan(plan.package, plan.project).items != plan.items -> {:error, :changed}
          Enum.any?(plan.items, &(&1.action == :conflict)) -> {:error, "Some tables do not fit."}
          true -> write(plan.items, plan.project, user_id, from)
        end
      end)

    with {:ok, ids} <- result do
      # The next call of an API that changed compiles its new code
      for %{kind: "api", action: :update, record: api} <- plan.items, do: Apis.forget_code(api)
      {:ok, Flows.get_project_flow(plan.project.id, ids[{"flow", plan.package.main}])}
    end
  end

  @doc """
  Creates in the project what a template `needs`, and gives its definition with the ids of there.
  What the project already has is used as it is.
  """
  @spec bring(map(), map() | nil, Project.t(), integer() | nil) ::
          {:ok, map()} | {:error, String.t()}
  def bring(definition, nil, _project, _user_id), do: {:ok, definition}

  def bring(definition, needs, project, user_id) do
    with {:ok, package} <- Package.new(needs) do
      items = Enum.map(plan(package, project).items, &keep_flow/1)

      written = Repo.transact(fn -> write(items, project, user_id, "a template") end)
      with {:ok, ids} <- written, do: {:ok, resolve(definition, ids)}
    end
  end

  defp keep_flow(%{kind: "flow", record: %{}} = item), do: %{item | action: :same}
  defp keep_flow(item), do: item

  defp write(items, project, user_id, from) do
    {flows, others} = Enum.split_with(items, &(&1.kind == "flow"))

    with {:ok, ids} <- write_each(others, %{}, &write_item(&1, project, user_id)) do
      # Two flows can call each other, so all of them have an id before the first one exists
      ids =
        for item <- flows, into: ids do
          {{"flow", item.entry.slug},
           if(item.record, do: item.record.id, else: Ecto.UUID.generate())}
        end

      with {:ok, _written} <-
             write_each(flows, %{}, &write_flow(&1, ids, project, user_id, "From #{from}")),
           :ok <- set_error_flows(flows, ids, project),
           do: {:ok, ids}
    end
  end

  defp write_each(items, ids, fun) do
    Enum.reduce_while(items, {:ok, ids}, fn item, {:ok, ids} ->
      case fun.(item) do
        {:ok, record} -> {:cont, {:ok, Map.put(ids, {item.kind, item.entry.slug}, record.id)}}
        {:error, reason} -> {:halt, {:error, "\"#{item.entry.name}\": #{reason_text(reason)}"}}
      end
    end)
  end

  defp write_item(%{action: :same, record: record}, _project, _user_id), do: {:ok, record}

  defp write_item(%{action: :conflict}, _project, _user_id),
    do: {:error, "its columns do not fit"}

  defp write_item(%{kind: "table", action: :create, entry: entry}, project, _user_id) do
    Tables.create(project, %{
      slug: entry.slug,
      name: entry.name,
      description: entry.description,
      columns: Enum.map(entry.columns, &column/1)
    })
  end

  defp write_item(%{kind: "table", record: table, changes: changes}, _project, _user_id) do
    options = Map.new(changes.options, &{&1.name, &1.options})

    there =
      for column <- table.columns do
        column
        |> column()
        |> Map.merge(%{
          id: column.id,
          options: column.options ++ Map.get(options, column.name, [])
        })
      end

    # The rows that the table has are without a value for them
    added = for column <- changes.columns, do: %{column(column) | required: false}
    Tables.update(table, %{columns: there ++ added})
  end

  defp write_item(%{kind: "knowledge", entry: entry}, project, _user_id),
    do: Knowledge.create(project, Map.take(entry, [:slug, :name, :description, :language]))

  defp write_item(%{kind: "api", action: :create, entry: entry}, project, user_id) do
    attrs =
      entry
      |> Map.from_struct()
      |> Map.delete(:files)
      |> Map.merge(%{
        status: "compiled",
        organization_id: project.organization_id,
        project_id: project.id,
        user_id: user_id
      })

    with {:ok, api} <- Apis.create_api(attrs), do: write_code(api, entry, user_id)
  end

  defp write_item(%{kind: "api", entry: entry, record: api}, _project, user_id) do
    attrs = Map.take(entry, [:method, :param_schema, :example_request, :example_response])
    with {:ok, api} <- Apis.update_api(api, attrs), do: write_code(api, entry, user_id)
  end

  defp write_code(api, entry, user_id) do
    there = Map.new(Apis.list_files(api.id), &{&1.path, &1})

    changed =
      for file <- entry.files,
          there[file.path] == nil or there[file.path].content != file.content,
          do: Map.from_struct(file)

    gone = Map.drop(there, Enum.map(entry.files, & &1.path))

    Enum.each(gone, fn {_path, file} -> {:ok, _file} = Apis.delete_file(file) end)
    {:ok, _files} = Apis.upsert_files(api, changed, %{source: "import", created_by_id: user_id})

    case Compiler.compile_files(api, Apis.get_source_for_compilation(api.id)) do
      {:ok, _module} -> {:ok, api}
      {:error, _reason} -> {:error, "its code does not compile"}
    end
  end

  defp write_flow(%{action: :same, record: flow}, _ids, _project, _user_id, _from),
    do: {:ok, flow}

  defp write_flow(%{action: :create, entry: entry}, ids, project, user_id, from) do
    Flows.create_flow(%{
      id: ids[{"flow", entry.slug}],
      slug: entry.slug,
      name: entry.name,
      description: entry.description,
      definition: resolve(entry.definition, ids),
      organization_id: project.organization_id,
      project_id: project.id,
      user_id: user_id,
      summary: from
    })
  end

  defp write_flow(%{entry: entry, record: flow}, ids, _project, user_id, from) do
    Flows.update_definition(flow, resolve(entry.definition, ids), %{
      origin: "copied",
      summary: from,
      user_id: user_id
    })
  end

  defp set_error_flows(items, ids, project) do
    for %{action: action, entry: entry} <- items, action != :same do
      flow = Flows.get_project_flow(project.id, ids[{"flow", entry.slug}])
      {:ok, _flow} = Flows.set_error_flow(flow, ids[{"flow", entry.error_flow}])
    end

    :ok
  end

  defp resolve(definition, ids), do: References.resolve(definition, &ids[&1])

  defp column(column), do: Map.take(column, [:name, :type, :required, :unique, :options])

  defp reason_text(%Ecto.Changeset{} = changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(fn {message, _options} -> message end)
    |> Enum.map_join("; ", fn {field, messages} -> "#{field} #{error_text(messages)}" end)
  end

  defp reason_text(reason) when is_binary(reason), do: reason
  defp reason_text(_reason), do: "could not be saved"

  defp error_text(messages) do
    messages
    |> Enum.flat_map(fn
      message when is_binary(message) -> [message]
      nested -> nested |> Map.values() |> List.flatten()
    end)
    |> Enum.join(", ")
  end
end

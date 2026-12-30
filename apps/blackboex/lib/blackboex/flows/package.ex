defmodule Blackboex.Flows.Package do
  @moduledoc """
  A flow with all that it needs, outside of its project: its sub-flows and its error flow, the APIs
  that its AI uses, its tables without rows, and its collections without documents.

  It is what goes to another project and what is in the file that a person downloads. There are no
  ids: everything is named by its slug, which is how `Blackboex.Flows.Transfer` finds it again in
  the other project. It never has a secret (`Blackboex.Flows.Secrets`).
  """

  use Blackboex.Schema

  alias Blackboex.Apis
  alias Blackboex.Apis.ApiFile
  alias Blackboex.FlowExecutor.BlackboexFlow
  alias Blackboex.FlowExecutor.EnvResolver
  alias Blackboex.Flows
  alias Blackboex.Flows.Flow
  alias Blackboex.Flows.References
  alias Blackboex.Flows.Secrets
  alias Blackboex.Knowledge
  alias Blackboex.ProjectEnvVars
  alias Blackboex.Slug
  alias Blackboex.Tables
  alias Blackboex.Tables.Column

  @type t :: %__MODULE__{}

  @format "blackboex.flow"
  @version 1
  @max_items 100

  @flow ~w(slug name description definition error_flow)a
  @api ~w(slug name description template_type method param_schema example_request example_response
    requires_auth)a
  @api_file ~w(path content file_type)a
  @table ~w(slug name description)a
  @column ~w(name type required unique options)a
  @collection ~w(slug name description language)a

  embedded_schema do
    field :main, :string

    embeds_many :flows, PackedFlow, primary_key: false do
      field :slug, :string
      field :name, :string
      field :description, :string
      field :definition, :map, default: %{}
      field :error_flow, :string
    end

    embeds_many :apis, PackedApi, primary_key: false do
      field :slug, :string
      field :name, :string
      field :description, :string
      field :template_type, :string
      field :method, :string
      field :param_schema, :map
      field :example_request, :map
      field :example_response, :map
      field :requires_auth, :boolean, default: false

      embeds_many :files, PackedFile, primary_key: false do
        field :path, :string
        field :content, :string
        field :file_type, :string
      end
    end

    embeds_many :tables, PackedTable, primary_key: false do
      field :slug, :string
      field :name, :string
      field :description, :string
      embeds_many :columns, Column
    end

    embeds_many :collections, PackedCollection, primary_key: false do
      field :slug, :string
      field :name, :string
      field :description, :string
      field :language, :string
    end
  end

  # ── Build ────────────────────────────────────────────────────

  @doc "The package of a flow, from what its project has now."
  @spec build(Flow.t()) :: t()
  def build(%Flow{} = flow) do
    env = ProjectEnvVars.load_runtime_map(flow.project_id)
    records = walk([{{"flow", flow.id}, flow}], flow.project_id, [])
    of_kind = fn kind -> for {{^kind, _id}, record} <- records, do: record end

    %__MODULE__{
      main: flow.slug,
      flows: pack_flows(of_kind.("flow"), env),
      apis: Enum.map(of_kind.("api"), &pack_api(&1, env)),
      tables: Enum.map(of_kind.("table"), &pack_table/1),
      collections:
        Enum.map(
          of_kind.("knowledge"),
          &struct(__MODULE__.PackedCollection, Map.take(&1, @collection))
        )
    }
  end

  @doc "Flows as a package has them: with slugs for what they use, and without secrets."
  @spec pack_flows([Flow.t()], %{String.t() => String.t()}) :: [struct()]
  def pack_flows(flows, env) do
    definitions =
      flows
      |> Enum.map(fn flow -> References.resolve(flow.definition, &slug(&1, flow.project_id)) end)
      |> Secrets.hide(env)

    for {flow, definition} <- Enum.zip(flows, definitions) do
      error_flow = Flows.error_flow(flow)

      struct(__MODULE__.PackedFlow, %{
        slug: flow.slug,
        name: flow.name,
        description: flow.description,
        definition: definition,
        error_flow: error_flow && error_flow.slug
      })
    end
  end

  @spec pack_api(Apis.Api.t(), %{String.t() => String.t()}) :: struct()
  def pack_api(api, env) do
    files =
      for file <- Apis.list_files(api.id) do
        struct(__MODULE__.PackedApi.PackedFile, %{
          path: file.path,
          content: Secrets.hide_code(file.content || "", env),
          file_type: file.file_type
        })
      end

    struct(__MODULE__.PackedApi, api |> Map.take(@api) |> Map.put(:files, files))
  end

  defp pack_table(table),
    do:
      struct(
        __MODULE__.PackedTable,
        table |> Map.take(@table) |> Map.put(:columns, table.columns)
      )

  # Two flows can call each other, so each thing enters once
  defp walk([], _project_id, found), do: Enum.reverse(found)

  defp walk([{reference, record} | rest], project_id, found) do
    if List.keymember?(found, reference, 0) do
      walk(rest, project_id, found)
    else
      used =
        for reference <- uses(record),
            record = fetch(reference, project_id),
            do: {reference, record}

      walk(rest ++ used, project_id, [{reference, record} | found])
    end
  end

  defp uses(%Flow{} = flow) do
    error_flow = if flow.error_flow_id, do: [{"flow", flow.error_flow_id}], else: []
    References.list(flow.definition) ++ error_flow
  end

  defp uses(_other), do: []

  defp slug(reference, project_id) do
    record = fetch(reference, project_id)
    record && record.slug
  end

  defp fetch({"flow", id}, project_id), do: Flows.get_project_flow(project_id, id)
  defp fetch({"api", id}, project_id), do: Apis.get_project_api(project_id, id)
  defp fetch({"table", id}, project_id), do: Tables.get(project_id, id)
  defp fetch({"knowledge", id}, project_id), do: Knowledge.get(project_id, id)

  @doc "The names of the variables that its flows and its APIs read."
  @spec env_names(t()) :: [String.t()]
  def env_names(%__MODULE__{} = package) do
    in_flows = Enum.flat_map(package.flows, &EnvResolver.names(&1.definition))

    in_apis =
      for api <- package.apis,
          %{file_type: "source", content: code} <- api.files,
          [name] <- Regex.scan(~r/\benv\(\s*"(\w+)"/, code || "", capture: :all_but_first),
          do: name

    Enum.sort(Enum.uniq(in_flows ++ in_apis))
  end

  # ── File ─────────────────────────────────────────────────────

  @spec encode(t()) :: String.t()
  def encode(%__MODULE__{} = package) do
    Jason.encode!(
      %{
        format: @format,
        version: @version,
        main: package.main,
        flows: Enum.map(package.flows, &Map.take(&1, @flow)),
        apis:
          for(
            api <- package.apis,
            do:
              api
              |> Map.take(@api)
              |> Map.put(:files, Enum.map(api.files, &Map.take(&1, @api_file)))
          ),
        tables:
          for(
            table <- package.tables,
            do:
              table
              |> Map.take(@table)
              |> Map.put(:columns, Enum.map(table.columns, &Map.take(&1, @column)))
          ),
        collections: Enum.map(package.collections, &Map.take(&1, @collection))
      },
      pretty: true
    )
  end

  @doc "Reads a file. The error is for people."
  @spec decode(binary()) :: {:ok, t()} | {:error, String.t()}
  def decode(content) do
    # PostgreSQL has no texts with this character
    with false <- content =~ "\\u0000" or content =~ <<0>>,
         {:ok, %{"format" => @format, "version" => version} = file} <- Jason.decode(content) do
      if version == @version,
        do: with_main(new(file)),
        else: {:error, "This file comes from another version of Blackboex."}
    else
      _other -> {:error, "This is not a file that Blackboex exported."}
    end
  end

  defp with_main({:ok, package}) do
    if Enum.any?(package.flows, &(&1.slug == package.main)),
      do: {:ok, package},
      else: {:error, "This file cannot be used: its main flow is missing."}
  end

  defp with_main(error), do: error

  @doc "A package from its data, such as what a template needs."
  @spec new(map()) :: {:ok, t()} | {:error, String.t()}
  def new(data) do
    changeset =
      %__MODULE__{}
      |> cast(data, [:main])
      |> cast_embed(:flows, with: &flow_changeset/2)
      |> cast_embed(:apis, with: &api_changeset/2)
      |> cast_embed(:tables, with: &table_changeset/2)
      |> cast_embed(:collections, with: &item_changeset(&1, &2, @collection))
      |> check_items()

    with {:error, changeset} <- apply_action(changeset, :read),
         do: {:error, problem(changeset)}
  end

  defp check_items(changeset) do
    Enum.reduce([:flows, :apis, :tables, :collections], changeset, fn kind, changeset ->
      slugs = changeset |> get_embed(kind, :struct) |> Enum.map(& &1.slug)

      cond do
        length(slugs) > @max_items -> add_error(changeset, kind, "are more than #{@max_items}")
        slugs != Enum.uniq(slugs) -> add_error(changeset, kind, "have two with the same slug")
        true -> changeset
      end
    end)
  end

  defp item_changeset(item, data, fields) do
    item
    |> cast(data, fields)
    |> validate_required([:slug, :name])
    |> Slug.put(:name)
  end

  defp flow_changeset(flow, data) do
    flow
    |> item_changeset(data, @flow)
    |> validate_change(:definition, fn :definition, definition ->
      # The definition is right or wrong with ids, and here it has slugs
      case BlackboexFlow.validate(
             References.resolve(definition, fn _any -> Ecto.UUID.generate() end)
           ) do
        :ok -> []
        {:error, _reason} when definition == %{} -> []
        {:error, reason} -> [definition: reason]
      end
    end)
  end

  defp api_changeset(api, data) do
    api
    |> item_changeset(data, @api)
    |> cast_embed(:files,
      with: fn file, data ->
        file
        |> cast(data, @api_file, empty_values: [])
        |> validate_required([:path, :file_type])
        |> validate_inclusion(:file_type, ~w(source test config doc))
        |> ApiFile.validate_path()
      end
    )
  end

  defp table_changeset(table, data) do
    table |> item_changeset(data, @table) |> cast_embed(:columns, required: true)
  end

  # The first problem, with the name of what has it
  defp problem(changeset) do
    embeds = for {_kind, items} <- changeset.changes, is_list(items), item <- items, do: item

    case Enum.find(embeds, &(not &1.valid?)) do
      nil ->
        "This file cannot be used: #{first_error(changeset)}."

      %{changes: changes} = item ->
        "\"#{changes[:name] || changes[:slug]}\" cannot be used: #{first_error(item)}."
    end
  end

  defp first_error(changeset) do
    changeset
    |> traverse_errors(fn {message, _options} -> message end)
    |> Enum.find_value(&error_text/1)
  end

  # It already says which step
  defp error_text({:definition, [message | _rest]}), do: message

  defp error_text({field, [message | _rest]}) when is_binary(message), do: "#{field} #{message}"

  defp error_text({_field, items}) when is_list(items),
    do: Enum.find_value(items, fn errors -> Enum.find_value(errors, &error_text/1) end)
end

defmodule Blackboex.Apis.Code do
  @moduledoc """
  The only way to change the code of an API: a person who edits it, a proposal that is accepted and
  an old version that comes back all go through here.

  The files are only saved when they compile. Together with them come the schemas, what
  the checks say (`Blackboex.Apis.CodeReport`) and a new version. The next call already
  runs the new code: an API that is published does not need to be published again.
  """

  alias Blackboex.Apis.Api
  alias Blackboex.Apis.ApiFile
  alias Blackboex.Apis.ApiVersion
  alias Blackboex.Apis.CodeReport
  alias Blackboex.Apis.Files
  alias Blackboex.Apis.Registry
  alias Blackboex.Apis.Versions
  alias Blackboex.CodeGen
  alias Blackboex.CodeGen.Compiler
  alias Blackboex.Repo

  require Logger

  @handler "/src/handler.ex"

  @type saved :: %{api: Api.t(), version: ApiVersion.t(), files: [ApiFile.t()]}
  @type problem :: {:compilation, [String.t()]} | Ecto.Changeset.t()

  @doc """
  Saves files, as `%{path: path, content: content}`. The others stay as they are.

  Options:

    * `:source` - of the version, `"manual_edit"` when it is not given
    * `:message` - what changed
    * `:user_id` - who did it
    * `:attrs` - other fields of the API to save together
    * `:report` - what the checks said, when they already ran for these files
    * `:only_these` - deletes the files that are not in the list
  """
  @spec save(Api.t(), [map()], keyword()) :: {:ok, saved()} | {:error, problem()}
  def save(%Api{} = api, files, opts \\ []) do
    files = Enum.map(files, &normalize/1)
    all = if opts[:only_these], do: files, else: merge(Files.list_files(api.id), files)
    sources = all |> of_type("source") |> Enum.sort_by(&{&1.path != @handler, &1.path})

    with {:ok, module} <- compile(api, sources) do
      report = CodeReport.build(sources, of_type(all, "test"), opts[:report])

      case write(api, files, module, report, opts) do
        {:ok, saved} ->
          replace_running(saved.api, module)
          {:ok, saved}

        {:error, reason} ->
          Compiler.unload(module)
          {:error, reason}
      end
    end
  end

  @doc "Brings back the files of a version, as a new version."
  @spec restore_version(Api.t(), integer(), integer() | nil) ::
          {:ok, saved()} | {:error, :version_not_found | problem()}
  def restore_version(%Api{} = api, number, user_id \\ nil) do
    case Versions.get_version(api.id, number) do
      nil ->
        {:error, :version_not_found}

      version ->
        save(api, version.file_snapshots,
          source: "rollback",
          message: "Back to version #{number}",
          user_id: user_id,
          only_these: true
        )
    end
  end

  @doc "Registers the compiled code that answers the calls."
  @spec register(Api.t(), module()) :: :ok
  def register(%Api{} = api, module) do
    Registry.register(api.id, module,
      requires_auth: api.requires_auth,
      visibility: api.visibility
    )
  end

  @doc "Forgets the compiled code. The next call compiles the files as they are."
  @spec forget(Api.t()) :: :ok
  def forget(%Api{} = api) do
    running = running_module(api)
    Registry.unregister(api.id)
    Compiler.unload(running)
    Compiler.unload(api)
  end

  # ── Private ─────────────────────────────────────────────────

  # Its own name, so that the code that answers now stays until everything is saved
  defp compile(%Api{} = api, sources) do
    case CodeGen.compile_files(%Api{api | id: Ecto.UUID.generate()}, sources) do
      {:ok, module} -> {:ok, module}
      {:error, {_step, problems}} -> {:error, {:compilation, readable(problems)}}
    end
  end

  defp readable(problems) do
    problems
    |> List.wrap()
    |> Enum.flat_map(&String.split(&1, "\n", trim: true))
    |> Enum.map(fn problem ->
      problem
      |> String.replace(~r/ \(expected Blackboex\.DynamicApi\.Api_[0-9a-f_]+ to define .*?\)/, "")
      |> String.replace(~r/Blackboex\.DynamicApi\.Api_[0-9a-f_]+\.?/, "")
    end)
  end

  defp write(api, files, module, report, opts) do
    attrs =
      (opts[:attrs] || %{})
      |> Map.merge(CodeGen.extract_schema_attrs(module))
      |> Map.merge(%{status: status(api), validation_report: report})

    revision = %{
      source: opts[:source] || "manual_edit",
      message: opts[:message],
      created_by_id: opts[:user_id]
    }

    version = %{
      source: revision.source,
      prompt: revision.message,
      created_by_id: revision.created_by_id,
      compilation_status: "success"
    }

    Repo.transact(fn ->
      with {:ok, api} <- api |> Api.update_changeset(attrs) |> Repo.update(),
           {:ok, written} <- Files.upsert_files(api, files, revision),
           :ok <- delete_others(api, files, opts[:only_these]),
           {:ok, version} <- Versions.create_version(api, version) do
        {:ok, %{api: api, version: version, files: written}}
      end
    end)
  end

  defp status(%Api{status: "published"}), do: "published"
  defp status(%Api{}), do: "compiled"

  defp delete_others(_api, _files, nil), do: :ok

  defp delete_others(api, files, true) do
    paths = Enum.map(files, & &1.path)

    for file <- Files.list_files(api.id), file.path not in paths, do: Files.delete_file(file)
    :ok
  end

  defp replace_running(api, module) do
    previous = running_module(api)
    register(api, module)
    if previous != module, do: Compiler.unload(previous)
    :ok
  catch
    # What is saved is right: the next call compiles it
    :exit, reason -> Logger.warning("API #{api.id} was not registered: #{inspect(reason)}")
  end

  defp running_module(api) do
    case Registry.lookup(api.id) do
      {:ok, module, _metadata} -> module
      {:error, _reason} -> nil
    end
  end

  defp merge(current, changed) do
    paths = Enum.map(changed, & &1.path)
    Enum.reject(Enum.map(current, &normalize/1), &(&1.path in paths)) ++ changed
  end

  defp of_type(files, type), do: Enum.filter(files, &(&1.file_type == type))

  # Files come from the database, from the browser and from the JSON of a version
  defp normalize(file) do
    path = value(file, :path)

    %{
      path: path,
      content: value(file, :content) || "",
      file_type: value(file, :file_type) || Files.infer_file_type(path)
    }
  end

  defp value(file, key), do: Map.get(file, key) || Map.get(file, Atom.to_string(key))
end

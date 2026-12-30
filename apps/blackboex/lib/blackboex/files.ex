defmodule Blackboex.Files do
  @moduledoc """
  The files of a project: what people send in forms and chats, what other systems send to a flow,
  what a flow receives, and what somebody uploads.

  Data never has the content. It has a **reference**, a map that any JSON can carry:

      %{"file_id" => _, "name" => "invoice.pdf", "type" => "application/pdf", "size" => 1024}

  The id is what counts. `resolve/2` writes the rest again from the database, so nobody can lie
  about a file, or use one of another project.

  A file stays while an execution or a row of a table has it (`FileUse`), or while a person keeps
  it. `clean/0` deletes the others.
  """

  import Ecto.Query, only: [limit: 2, lock: 2, select: 3, exclude: 2]

  alias Blackboex.Accounts.User
  alias Blackboex.Audit
  alias Blackboex.Files.Content
  alias Blackboex.Files.ContentType
  alias Blackboex.Files.FileQueries
  alias Blackboex.Files.FileUse
  alias Blackboex.Files.StoredFile
  alias Blackboex.Files.Upload
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Knowledge.Document
  alias Blackboex.Projects
  alias Blackboex.Quality.TestCase
  alias Blackboex.Repo
  alias Blackboex.Tables.Row

  @page_size 48
  @max_name 200
  @batch 200

  @type ref :: %{String.t() => term()}

  # ── Save ─────────────────────────────────────────────────────

  @doc """
  Saves what arrived. `attrs` has the `:source` and, when they matter, `:created_by_id` and `:kept`.
  """
  @spec store(Ecto.UUID.t(), Upload.t(), map()) :: {:ok, StoredFile.t()} | {:error, String.t()}
  def store(project_id, upload, attrs) do
    with {:ok, file} <- new(project_id, upload, attrs), do: save(file)
  end

  @doc """
  Saves several, by the name of their field, and then what has them, with `then`. When something
  cannot be saved, nothing is. The problems of the files are by the name of the field.
  """
  @spec store_all(
          Ecto.UUID.t(),
          %{String.t() => [Upload.t()]},
          map(),
          (%{String.t() => [StoredFile.t()]} -> {:ok, result} | {:error, term()})
        ) :: {:ok, result} | {:error, term()}
        when result: term()
  def store_all(project_id, uploads, attrs, then) do
    Repo.transact(fn ->
      with {:ok, stored} <- store_fields(project_id, uploads, attrs), do: then.(stored)
    end)
  end

  defp store_fields(project_id, uploads, attrs) do
    Enum.reduce_while(uploads, {:ok, %{}}, fn {name, uploads}, {:ok, stored} ->
      results = Enum.map(uploads, &store(project_id, &1, attrs))

      case List.keyfind(results, :error, 0) do
        nil -> {:cont, {:ok, Map.put(stored, name, Keyword.values(results))}}
        {:error, problem} -> {:halt, {:error, %{name => problem}}}
      end
    end)
  end

  @doc "The file as it will be, with its id, before anything is saved. The error is for people."
  @spec new(Ecto.UUID.t(), Upload.t(), map()) :: {:ok, StoredFile.t()} | {:error, String.t()}
  def new(project_id, %Upload{} = upload, attrs) do
    {id, size, first_bytes} = measure(upload.content)

    cond do
      size == 0 ->
        {:error, "is empty"}

      size > max_size() ->
        {:error, "is larger than #{size_text(max_size())}"}

      true ->
        name = clean_name(upload.name)

        {:ok,
         struct!(
           %StoredFile{
             id: id,
             project_id: project_id,
             name: name,
             content_type: ContentType.detect(name, first_bytes),
             size: size,
             upload: upload
           },
           attrs
         )}
    end
  end

  @spec save(StoredFile.t()) :: {:ok, StoredFile.t()} | {:error, String.t()}
  def save(%StoredFile{project_id: id, upload: %{content: %Content{project_id: id}}} = file) do
    content = file.upload.content

    Repo.transact(fn ->
      if Content.lock(content) do
        saved = insert(file)
        Content.keep(content)
        {:ok, saved}
      else
        {:error, "is no longer here. Choose it again"}
      end
    end)
  end

  def save(%StoredFile{upload: %Upload{content: data}} = file) do
    if room?(file.project_id, file.size) do
      Repo.transact(fn ->
        content = %{Content.start(file.project_id) | id: file.id}
        saved = insert(file)
        content |> Content.add_all(data) |> Content.keep()
        {:ok, saved}
      end)
    else
      {:error, "does not fit: the files of this project already take all its space"}
    end
  end

  defp insert(file), do: Repo.insert!(%{file | upload: nil})

  # ── Arrive in pieces ─────────────────────────────────────────

  @doc """
  Starts to receive a content, before somebody saves its file. `size` is the one that the sender
  says. The result goes in the `content` of an `%Upload{}`.
  """
  @spec receive_content(Ecto.UUID.t(), non_neg_integer()) ::
          {:ok, Content.t()} | {:error, :no_space}
  def receive_content(project_id, size),
    do:
      if(room?(project_id, size), do: {:ok, Content.start(project_id)}, else: {:error, :no_space})

  @spec add_content(Content.t(), binary()) :: Content.t()
  defdelegate add_content(content, data), to: Content, as: :add

  @doc "Deletes a content that nobody saves. When it already has a file, it stays."
  @spec discard_content(Content.t()) :: :ok
  defdelegate discard_content(content), to: Content, as: :discard

  @doc "How many bytes a piece should have."
  @spec piece_size() :: pos_integer()
  defdelegate piece_size, to: Content

  # ── References ───────────────────────────────────────────────

  @spec reference(StoredFile.t()) :: ref()
  def reference(%StoredFile{} = file) do
    %{
      "file_id" => file.id,
      "name" => file.name,
      "type" => file.content_type,
      "size" => file.size
    }
  end

  @doc "Every reference inside some data, in the order they appear, without the repeated ones."
  @spec references(term()) :: [ref()]
  def references(data), do: data |> collect([]) |> Enum.reverse() |> Enum.uniq_by(& &1["file_id"])

  @doc """
  The data with each reference as the project has it. Something else that has a `file_id`, such as
  the data of another system, stays as it is.
  """
  @spec resolve(Ecto.UUID.t(), term()) :: term()
  def resolve(project_id, data), do: replace(data, by_id(project_id, references(data)))

  @doc "The references of some data whose file is not in the project."
  @spec missing(Ecto.UUID.t(), term()) :: [ref()]
  def missing(project_id, data) do
    references = references(data)
    files = by_id(project_id, references)
    Enum.reject(references, &is_map_key(files, &1["file_id"]))
  end

  # ── Uses ─────────────────────────────────────────────────────

  @doc "Records the files that an execution has, so they stay with it."
  @spec use_in_execution(Ecto.UUID.t(), term()) :: :ok
  def use_in_execution(execution_id, data) do
    if references(data) != [] do
      project_id = Repo.one!(FileQueries.project_of_execution(execution_id))
      insert_uses(project_id, data, :execution_id, execution_id)
    end

    :ok
  end

  @doc "Records the files that a row has now. The ones that it had before are free."
  @spec use_in_row(Ecto.UUID.t(), Row.t()) :: :ok
  def use_in_row(project_id, %Row{id: id, data: data}) do
    id |> FileQueries.uses_of_row() |> Repo.delete_all()
    insert_uses(project_id, data, :row_id, id)
  end

  @doc "Records the file that a document of a collection is made of."
  @spec use_in_document(Ecto.UUID.t(), Ecto.UUID.t()) :: :ok
  def use_in_document(document_id, file_id) do
    use = %{file_id: file_id, document_id: document_id}
    Repo.insert_all(FileUse, [use], on_conflict: :nothing)
    :ok
  end

  @doc "Records the files that a case of quality has now."
  @spec use_in_case(TestCase.t()) :: :ok
  def use_in_case(%TestCase{} = test_case) do
    test_case.id |> FileQueries.uses_of_case() |> Repo.delete_all()
    data = [test_case.input, test_case.answers]
    insert_uses(test_case.project_id, data, :case_id, test_case.id)
  end

  @doc """
  What has a file: the last executions, with their flow, the last rows, with their table, and the
  documents, with their collection, and the cases of quality, with their flow.
  """
  @spec uses(StoredFile.t()) :: %{
          executions: [FlowExecution.t()],
          rows: [Row.t()],
          documents: [Document.t()],
          cases: [TestCase.t()]
        }
  def uses(%StoredFile{id: id}) do
    %{
      executions: id |> FileQueries.executions() |> Repo.all(),
      rows: id |> FileQueries.rows() |> Repo.all(),
      documents: id |> FileQueries.documents() |> Repo.all(),
      cases: id |> FileQueries.cases() |> Repo.all()
    }
  end

  @spec use_counts([StoredFile.t()]) :: %{Ecto.UUID.t() => pos_integer()}
  def use_counts(files),
    do: files |> Enum.map(& &1.id) |> FileQueries.use_counts() |> Repo.all() |> Map.new()

  # ── Read ─────────────────────────────────────────────────────

  @doc "Never returns a file of another project."
  @spec get(Ecto.UUID.t(), String.t()) :: StoredFile.t() | nil
  def get(project_id, id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} ->
        project_id |> FileQueries.for_project() |> FileQueries.by_ids([id]) |> Repo.one()

      :error ->
        nil
    end
  end

  @doc "With who sent it, when it was somebody with an account."
  @spec with_author(StoredFile.t()) :: StoredFile.t()
  def with_author(file), do: Repo.preload(file, :created_by)

  @doc "A file of any project where the person can enter."
  @spec get_for_user(User.t(), String.t()) :: StoredFile.t() | nil
  def get_for_user(user, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %StoredFile{} = file <- StoredFile |> Repo.get(id) |> Repo.preload(:project),
         true <- Projects.can_enter?(user, file.project) do
      file
    else
      _not_theirs -> nil
    end
  end

  @doc "All the content, in memory."
  @spec read(StoredFile.t()) :: {:ok, binary()} | {:error, String.t()}
  def read(file) do
    case file |> stream() |> Enum.to_list() do
      [] -> {:error, "#{file.name} was deleted"}
      pieces -> {:ok, IO.iodata_to_binary(pieces)}
    end
  end

  @doc "The content in pieces, to send it without having all of it in memory."
  @spec stream(StoredFile.t()) :: Enumerable.t(binary())
  defdelegate stream(file), to: Content

  @doc "The last ones first. Options: `:kind`, `:search` and `:page`."
  @spec list(Ecto.UUID.t(), keyword()) :: [StoredFile.t()]
  def list(project_id, opts \\ []) do
    project_id
    |> filtered(opts)
    |> FileQueries.page(opts[:page] || 1, @page_size)
    |> Repo.all()
  end

  @doc "How many files the project has of each kind, and in `all`."
  @spec counts(Ecto.UUID.t(), String.t() | nil) :: %{String.t() => non_neg_integer()}
  def counts(project_id, search \\ nil) do
    empty = Map.new(ContentType.kinds(), &{&1, 0})

    counts =
      project_id
      |> FileQueries.for_project()
      |> FileQueries.search(search)
      |> FileQueries.by_type()
      |> Repo.all()
      |> Enum.reduce(empty, fn {type, count}, counts ->
        Map.update!(counts, ContentType.kind(type), &(&1 + count))
      end)

    Map.put(counts, "all", counts |> Map.values() |> Enum.sum())
  end

  @spec pages(non_neg_integer()) :: pos_integer()
  def pages(count), do: max(ceil(count / @page_size), 1)

  # ── Limits ───────────────────────────────────────────────────

  @doc "The bytes that a file can have."
  @spec max_size() :: pos_integer()
  def max_size, do: config(:max_size)

  @doc "The bytes that all the files of a project can have."
  @spec max_space() :: pos_integer()
  def max_space, do: config(:max_space)

  @spec used_space(Ecto.UUID.t()) :: non_neg_integer()
  def used_space(project_id), do: project_id |> FileQueries.space() |> Repo.one()

  defp room?(project_id, size), do: used_space(project_id) + size <= max_space()

  @doc "Bytes for people: `1.5 MB`."
  @spec size_text(non_neg_integer()) :: String.t()
  def size_text(bytes) when bytes < 1_000, do: "#{bytes} B"
  def size_text(bytes) when bytes < 1_000_000, do: "#{round(bytes / 1_000)} KB"
  def size_text(bytes) when bytes < 1_000_000_000, do: "#{decimal(bytes / 1_000_000)} MB"
  def size_text(bytes), do: "#{decimal(bytes / 1_000_000_000)} GB"

  # ── Share ────────────────────────────────────────────────────

  @doc """
  The address where anyone can download the file, for some days. A file has one address: asking
  again gives the same one, with more time.
  """
  @spec open_link(StoredFile.t(), pos_integer()) :: {StoredFile.t(), String.t()}
  def open_link(%StoredFile{} = file, days) do
    now = DateTime.utc_now()
    wanted = DateTime.add(now, days, :day)
    open? = file.link_expires_at != nil and DateTime.after?(file.link_expires_at, now)
    expires_at = if open?, do: Enum.max([file.link_expires_at, wanted], DateTime), else: wanted
    token = if open?, do: file.link_token, else: new_token()

    file =
      file
      |> Ecto.Changeset.change(link_token: token, link_expires_at: expires_at)
      |> Repo.update!()

    {file, shared_url(file)}
  end

  @doc "A person opens the file to who has the address, for some days. See `open_link/2`."
  @spec share(StoredFile.t(), pos_integer()) :: {StoredFile.t(), String.t()}
  def share(file, days) do
    {file, address} = open_link(file, days)
    {Audit.record(file, "file.shared", detail: "for #{days} days"), address}
  end

  @doc "The address of a file that `share/2` opened."
  @spec shared_url(StoredFile.t()) :: String.t()
  def shared_url(%StoredFile{link_token: token}), do: Blackboex.public_url("/d/#{token}")

  @doc "The address stops working at once."
  @spec stop_sharing(StoredFile.t()) :: StoredFile.t()
  def stop_sharing(%{link_token: nil} = file), do: file

  def stop_sharing(file),
    do:
      file
      |> Ecto.Changeset.change(link_token: nil, link_expires_at: nil)
      |> Repo.update!()
      |> Audit.record("file.unshared")

  @spec get_shared(String.t()) :: StoredFile.t() | nil
  def get_shared(token), do: token |> FileQueries.by_link(DateTime.utc_now()) |> Repo.one()

  # ── Delete ───────────────────────────────────────────────────

  @doc "With `true` the file stays also when nothing uses it."
  @spec keep(StoredFile.t(), boolean()) :: StoredFile.t()
  def keep(file, kept?), do: file |> Ecto.Changeset.change(kept: kept?) |> Repo.update!()

  @doc "Deletes a file at once, also when something uses it."
  @spec delete(StoredFile.t()) :: :ok
  def delete(%StoredFile{} = file) do
    file |> Repo.delete(allow_stale: true) |> Audit.record("file.deleted")
    :ok
  end

  @doc """
  Deletes the files that nothing uses and that arrived more than a day ago, and the contents that
  nobody saved in an hour.
  """
  @spec clean() :: :ok
  def clean do
    now = DateTime.utc_now()
    now |> DateTime.add(-1, :day) |> delete_unused()
    now |> DateTime.add(-1, :hour) |> Content.discard_before()
  end

  # ── Private ──────────────────────────────────────────────────

  # Who starts to use a file at the same time waits for the lock, or makes the second query see it
  defp delete_unused(before) do
    {:ok, count} =
      Repo.transact(fn ->
        ids =
          before
          |> FileQueries.unused()
          |> select([f], f.id)
          |> limit(@batch)
          |> lock("FOR UPDATE SKIP LOCKED")
          |> Repo.all()

        {count, _files} =
          before
          |> FileQueries.unused()
          |> FileQueries.by_ids(ids)
          |> exclude(:order_by)
          |> Repo.delete_all()

        {:ok, count}
      end)

    if count == @batch, do: delete_unused(before), else: :ok
  end

  defp filtered(project_id, opts) do
    query = project_id |> FileQueries.for_project() |> FileQueries.search(opts[:search])

    case opts[:kind] do
      kind when kind in [nil, "all"] -> query
      kind -> FileQueries.by_types(query, types_of(project_id, kind))
    end
  end

  # A kind is a rule about types, so it applies to the types that the project has
  defp types_of(project_id, kind) do
    types = project_id |> FileQueries.for_project() |> FileQueries.by_type() |> Repo.all()
    for {type, _count} <- types, ContentType.kind(type) == kind, do: type
  end

  defp insert_uses(project_id, data, owner, id) do
    uses =
      for {file_id, _file} <- by_id(project_id, references(data)),
          do: %{:file_id => file_id, owner => id}

    Repo.insert_all(FileUse, uses, on_conflict: :nothing)
    :ok
  end

  defp by_id(_project_id, []), do: %{}

  defp by_id(project_id, references) do
    ids = Enum.map(references, & &1["file_id"])

    project_id
    |> FileQueries.for_project()
    |> FileQueries.by_ids(ids)
    |> Repo.all()
    |> Map.new(&{&1.id, &1})
  end

  defp collect(%{"file_id" => id} = map, found) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> [%{map | "file_id" => id} | found]
      :error -> found
    end
  end

  defp collect(%{} = map, found) when not is_struct(map),
    do: Enum.reduce(map, found, fn {_key, value}, found -> collect(value, found) end)

  defp collect(list, found) when is_list(list), do: Enum.reduce(list, found, &collect/2)
  defp collect(_value, found), do: found

  defp replace(%{"file_id" => id} = map, files) when is_binary(id) do
    with {:ok, id} <- Ecto.UUID.cast(id), %{^id => file} <- files do
      reference(file)
    else
      _not_a_file -> map
    end
  end

  defp replace(%{} = map, files) when not is_struct(map),
    do: Map.new(map, fn {key, value} -> {key, replace(value, files)} end)

  defp replace(list, files) when is_list(list), do: Enum.map(list, &replace(&1, files))
  defp replace(value, _files), do: value

  defp measure(%Content{id: id, size: size, first_bytes: first_bytes}),
    do: {id, size, first_bytes}

  defp measure(data) when is_binary(data),
    do: {Ecto.UUID.generate(), byte_size(data), Content.first_bytes(data)}

  # Only the last part of a path, without what could break a header or a screen
  defp clean_name(name) do
    name =
      name
      |> String.replace_invalid("")
      |> String.split(["/", "\\"])
      |> List.last()
      |> String.replace(~r/[\p{C}"]/u, "")
      |> String.trim()

    extension = Path.extname(name)

    cond do
      name in ["", ".", ".."] -> "file"
      String.length(name) <= @max_name -> name
      String.length(extension) > 20 -> String.slice(name, 0, @max_name)
      true -> String.slice(name, 0, @max_name - String.length(extension)) <> extension
    end
  end

  defp new_token, do: 24 |> :crypto.strong_rand_bytes() |> Base.url_encode64()

  defp decimal(number),
    do: number |> Float.round(1) |> to_string() |> String.replace_suffix(".0", "")

  defp config(key), do: Application.fetch_env!(:blackboex, __MODULE__)[key]
end

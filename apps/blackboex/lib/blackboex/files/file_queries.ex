defmodule Blackboex.Files.FileQueries do
  @moduledoc "Queries of files and of what uses them. No side effects."

  import Ecto.Query

  alias Blackboex.Files.Chunk
  alias Blackboex.Files.Content
  alias Blackboex.Files.FileUse
  alias Blackboex.Files.StoredFile
  alias Blackboex.FlowExecutions.FlowExecution
  alias Blackboex.Knowledge.Document
  alias Blackboex.Quality.TestCase
  alias Blackboex.SearchPattern
  alias Blackboex.Tables.Row
  alias Blackboex.Tenancy

  @spec for_project(Ecto.UUID.t()) :: Ecto.Query.t()
  def for_project(project_id), do: Tenancy.scope_project(StoredFile, project_id)

  @spec by_ids(Ecto.Queryable.t(), [Ecto.UUID.t()]) :: Ecto.Query.t()
  def by_ids(query, ids), do: where(query, [f], f.id in ^ids)

  @spec by_types(Ecto.Queryable.t(), [String.t()]) :: Ecto.Query.t()
  def by_types(query, types), do: where(query, [f], f.content_type in ^types)

  @spec search(Ecto.Queryable.t(), String.t() | nil) :: Ecto.Query.t()
  def search(query, text) when text in [nil, ""], do: query
  def search(query, text), do: where(query, [f], ilike(f.name, ^SearchPattern.contains(text)))

  @spec page(Ecto.Queryable.t(), pos_integer(), pos_integer()) :: Ecto.Query.t()
  def page(query, page, size) do
    from f in query,
      order_by: [desc: f.inserted_at, desc: f.id],
      limit: ^size,
      offset: ^((page - 1) * size)
  end

  @doc "How many files of each type."
  @spec by_type(Ecto.Queryable.t()) :: Ecto.Query.t()
  def by_type(query) do
    from f in query,
      group_by: f.content_type,
      select: {f.content_type, count(f.id)}
  end

  @doc "The space of the contents, also of the ones that still have no file."
  @spec space(Ecto.UUID.t()) :: Ecto.Query.t()
  def space(project_id) do
    from c in Chunk,
      where: c.project_id == ^project_id,
      select: type(coalesce(sum(c.size), 0), :integer)
  end

  @doc "The pieces of a content that has no file."
  @spec waiting(Content.t()) :: Ecto.Query.t()
  def waiting(%Content{id: id, project_id: project_id}) do
    from c in Chunk,
      where: c.content_id == ^id and c.project_id == ^project_id and is_nil(c.file_id)
  end

  @spec lock_positions(Ecto.Query.t()) :: Ecto.Query.t()
  def lock_positions(query), do: from(c in query, select: c.position, lock: "FOR UPDATE")

  @spec waiting_since(DateTime.t()) :: Ecto.Query.t()
  def waiting_since(time),
    do: from(c in Chunk, where: is_nil(c.file_id) and c.inserted_at < ^time)

  @spec piece(Ecto.UUID.t(), non_neg_integer()) :: Ecto.Query.t()
  def piece(id, position),
    do: from(c in Chunk, where: c.content_id == ^id and c.position == ^position, select: c.data)

  @spec by_link(String.t(), DateTime.t()) :: Ecto.Query.t()
  def by_link(token, now),
    do: from(f in StoredFile, where: f.link_token == ^token and f.link_expires_at > ^now)

  @doc "The ones that nothing uses, and that nobody asked to keep."
  @spec unused(DateTime.t()) :: Ecto.Query.t()
  def unused(before) do
    uses = from u in FileUse, where: u.file_id == parent_as(:file).id

    from f in StoredFile,
      as: :file,
      where: not f.kept and f.inserted_at < ^before,
      where: is_nil(f.link_expires_at) or f.link_expires_at < ^DateTime.utc_now(),
      where: not exists(uses)
  end

  @doc "How many executions and rows have each file."
  @spec use_counts([Ecto.UUID.t()]) :: Ecto.Query.t()
  def use_counts(ids) do
    from u in FileUse, where: u.file_id in ^ids, group_by: u.file_id, select: {u.file_id, count()}
  end

  @spec executions(Ecto.UUID.t()) :: Ecto.Query.t()
  def executions(file_id) do
    from e in FlowExecution,
      join: u in FileUse,
      on: u.execution_id == e.id,
      where: u.file_id == ^file_id,
      order_by: [desc: e.inserted_at],
      limit: 20,
      preload: :flow
  end

  @spec rows(Ecto.UUID.t()) :: Ecto.Query.t()
  def rows(file_id) do
    from r in Row,
      join: u in FileUse,
      on: u.row_id == r.id,
      where: u.file_id == ^file_id,
      order_by: [desc: r.inserted_at],
      limit: 20,
      preload: :table
  end

  @spec documents(Ecto.UUID.t()) :: Ecto.Query.t()
  def documents(file_id) do
    from d in Document,
      where: d.file_id == ^file_id,
      order_by: [asc: d.name],
      limit: 20,
      preload: :collection
  end

  @spec cases(Ecto.UUID.t()) :: Ecto.Query.t()
  def cases(file_id) do
    from c in TestCase,
      join: u in FileUse,
      on: u.case_id == c.id,
      where: u.file_id == ^file_id,
      order_by: [asc: c.name],
      limit: 20,
      preload: :flow
  end

  @spec uses_of_case(Ecto.UUID.t()) :: Ecto.Query.t()
  def uses_of_case(case_id), do: from(u in FileUse, where: u.case_id == ^case_id)

  @spec project_of_execution(Ecto.UUID.t()) :: Ecto.Query.t()
  def project_of_execution(id),
    do: from(e in FlowExecution, where: e.id == ^id, select: e.project_id)

  @spec uses_of_row(Ecto.UUID.t()) :: Ecto.Query.t()
  def uses_of_row(row_id), do: from(u in FileUse, where: u.row_id == ^row_id)
end

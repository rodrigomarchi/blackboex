defmodule Blackboex.Files.Content do
  @moduledoc """
  The content of the files, in pieces in the database. A file has the id of its content.

  The content arrives before anybody saves its file: `start/2`, `add/2` for each piece, and then
  `keep/1`, in the transaction that creates the file. What nobody keeps is deleted after an hour.
  """

  alias Blackboex.Files.Chunk
  alias Blackboex.Files.FileQueries
  alias Blackboex.Files.StoredFile
  alias Blackboex.Repo

  @piece 256_000

  @enforce_keys [:id, :project_id]
  defstruct [:id, :project_id, size: 0, pieces: 0, first_bytes: ""]

  @type t :: %__MODULE__{
          id: Ecto.UUID.t(),
          project_id: Ecto.UUID.t(),
          size: non_neg_integer(),
          pieces: non_neg_integer(),
          first_bytes: binary()
        }

  @doc "How many bytes a piece has."
  @spec piece_size() :: pos_integer()
  def piece_size, do: @piece

  @spec start(Ecto.UUID.t()) :: t()
  def start(project_id), do: %__MODULE__{id: Ecto.UUID.generate(), project_id: project_id}

  @spec add(t(), binary()) :: t()
  def add(%__MODULE__{} = content, ""), do: content

  def add(%__MODULE__{} = content, data) do
    Repo.insert!(%Chunk{
      content_id: content.id,
      project_id: content.project_id,
      position: content.pieces,
      size: byte_size(data),
      data: data
    })

    %{
      content
      | size: content.size + byte_size(data),
        pieces: content.pieces + 1,
        first_bytes: if(content.pieces == 0, do: first_bytes(data), else: content.first_bytes)
    }
  end

  @doc "All of a content that is in memory."
  @spec add_all(t(), binary()) :: t()
  def add_all(content, <<piece::binary-size(@piece), rest::binary>>),
    do: content |> add(piece) |> add_all(rest)

  def add_all(content, rest), do: add(content, rest)

  @spec first_bytes(binary()) :: binary()
  def first_bytes(data), do: binary_part(data, 0, min(byte_size(data), 16))

  @doc "Whether it is still there and without a file. Nothing deletes it until the transaction ends."
  @spec lock(t()) :: boolean()
  def lock(%__MODULE__{} = content),
    do: content |> FileQueries.waiting() |> FileQueries.lock_positions() |> Repo.all() != []

  @doc "Gives it to the file that has its id."
  @spec keep(t()) :: :ok
  def keep(%__MODULE__{id: id} = content) do
    content |> FileQueries.waiting() |> Repo.update_all(set: [file_id: id])
    :ok
  end

  @doc "Deletes it, when no file has it."
  @spec discard(t()) :: :ok
  def discard(%__MODULE__{} = content) do
    content |> FileQueries.waiting() |> Repo.delete_all()
    :ok
  end

  @doc "Deletes what arrived before a time and has no file."
  @spec discard_before(DateTime.t()) :: :ok
  def discard_before(time) do
    time |> FileQueries.waiting_since() |> Repo.delete_all()
    :ok
  end

  @doc "The pieces of a file, one at a time."
  @spec stream(StoredFile.t()) :: Enumerable.t(binary())
  def stream(%StoredFile{id: id}) do
    Stream.unfold(0, fn position ->
      case id |> FileQueries.piece(position) |> Repo.one() do
        nil -> nil
        data -> {data, position + 1}
      end
    end)
  end
end

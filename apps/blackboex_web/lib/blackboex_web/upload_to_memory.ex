defmodule BlackboexWeb.UploadToMemory do
  @moduledoc """
  Keeps a small file that a person sends in memory, so nothing goes to the disk:

      allow_upload(socket, :csv, accept: ~w(.csv), writer: &UploadToMemory.writer/3)

  `consume_uploaded_entries/3` receives `%{content: binary}`. Always give the upload a
  `:max_file_size`.
  """

  @behaviour Phoenix.LiveView.UploadWriter

  @doc "For the `:writer` option of `allow_upload/3`."
  @spec writer(atom(), Phoenix.LiveView.UploadEntry.t(), Phoenix.LiveView.Socket.t()) ::
          {module(), keyword()}
  def writer(_name, _entry, _socket), do: {__MODULE__, []}

  @impl true
  @spec init(keyword()) :: {:ok, iodata()}
  def init(_opts), do: {:ok, []}

  @impl true
  @spec meta(iodata()) :: %{content: binary()}
  def meta(parts), do: %{content: IO.iodata_to_binary(parts)}

  @impl true
  @spec write_chunk(binary(), iodata()) :: {:ok, iodata()}
  def write_chunk(part, parts), do: {:ok, [parts, part]}

  @impl true
  @spec close(iodata(), term()) :: {:ok, iodata()}
  def close(parts, _reason), do: {:ok, parts}
end

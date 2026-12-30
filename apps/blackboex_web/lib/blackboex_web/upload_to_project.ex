defmodule BlackboexWeb.UploadToProject do
  @moduledoc """
  Saves each piece of a file that a person sends in the project, as it arrives. Nothing goes to the
  disk, and the server never has all of it in memory. `BlackboexWeb.FileUploads` uses it.

  `consume_uploaded_entries/3` receives `%{content: %Blackboex.Files.Content{}}`.
  """

  @behaviour Phoenix.LiveView.UploadWriter

  alias Blackboex.Files
  alias Blackboex.Files.Content

  @type options :: %{project_id: Ecto.UUID.t(), size: non_neg_integer(), callers: [pid()]}

  @doc "For the `:writer` option of `allow_upload/3`."
  @spec writer(Ecto.UUID.t()) ::
          (term(), Phoenix.LiveView.UploadEntry.t(), Phoenix.LiveView.Socket.t() ->
             {module(), options()})
  def writer(project_id) do
    fn _name, entry, _socket ->
      callers = [self() | Process.get(:"$callers", [])]
      {__MODULE__, %{project_id: project_id, size: entry.client_size, callers: callers}}
    end
  end

  # The pieces arrive in a process of their own, which works for the one of the page
  @impl true
  @spec init(options()) :: {:ok, Content.t()} | {:error, :no_space}
  def init(%{project_id: project_id, size: size, callers: callers}) do
    Process.put(:"$callers", callers)
    Files.receive_content(project_id, size)
  end

  @impl true
  @spec meta(Content.t()) :: %{content: Content.t()}
  def meta(content), do: %{content: content}

  @impl true
  @spec write_chunk(binary(), Content.t()) :: {:ok, Content.t()}
  def write_chunk(data, content), do: {:ok, Files.add_content(content, data)}

  @impl true
  @spec close(Content.t(), :done | :cancel | {:error, term()}) :: {:ok, Content.t()}
  def close(content, :done), do: {:ok, content}

  def close(content, _cancelled) do
    Files.discard_content(content)
    {:ok, content}
  end
end

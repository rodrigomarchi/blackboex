defmodule BlackboexWeb.FileUploads do
  @moduledoc """
  The files that a person sends from a LiveView, as `Blackboex.Files.Upload`.

  `read/2` does not take them away, so when something else in the form is wrong they are still
  there. After all is well, `clear/2` does.
  """

  import Phoenix.LiveView

  alias Blackboex.Files
  alias Blackboex.Files.ContentType
  alias Blackboex.Files.StoredFile
  alias Blackboex.Files.Upload
  alias Blackboex.Policy
  alias BlackboexWeb.UploadToProject
  alias Phoenix.LiveView.Socket
  alias Phoenix.LiveView.UploadConfig
  alias Phoenix.LiveView.UploadEntry

  @type name :: atom() | String.t()

  @doc """
  The files go to the project as they arrive (`BlackboexWeb.UploadToProject`), and belong to nobody
  until something saves them. Options: `:kinds` (all of them when it is empty), `:max`, how many
  files, and `:progress`, as in `allow_upload/3`, to save each one when it arrives.
  """
  @spec allow(Socket.t(), name(), Ecto.UUID.t(), keyword()) :: Socket.t()
  def allow(socket, name, project_id, options \\ []) do
    kinds = options[:kinds] || []
    accept = if kinds == [] or "other" in kinds, do: :any, else: ContentType.extensions(kinds)

    allow_upload(
      socket,
      name,
      [
        accept: accept,
        max_entries: options[:max] || 1,
        max_file_size: Files.max_size(),
        chunk_size: Files.piece_size(),
        writer: UploadToProject.writer(project_id),
        auto_upload: true
      ] ++ Keyword.take(options, [:progress])
    )
  end

  @doc "One place to choose files for each field of files, with the name of the field."
  @spec allow_fields(Socket.t(), [map()], Ecto.UUID.t()) :: Socket.t()
  def allow_fields(socket, fields, project_id) do
    for %{max_files: max} = field when max > 0 <- fields, reduce: socket do
      socket -> allow(socket, field.name, project_id, kinds: field.kinds, max: max)
    end
  end

  @doc "What arrived. The error is when one of them cannot be sent, and the page already says why."
  @spec read(Socket.t(), name()) :: {:ok, [Upload.t()]} | {:error, String.t()}
  def read(socket, name) do
    upload = socket.assigns.uploads[name]

    cond do
      wrong?(upload) ->
        {:error, "check the files"}

      Enum.any?(upload.entries, &(not &1.done?)) ->
        {:error, "wait until the files arrive"}

      true ->
        {:ok,
         consume_uploaded_entries(socket, name, fn %{content: content}, entry ->
           {:postpone, %Upload{name: entry.client_name, content: content}}
         end)}
    end
  end

  @doc "The same for all the fields of files: `%{name => uploads}`, or the errors by name."
  @spec read_fields(Socket.t(), [map()]) ::
          {:ok, %{String.t() => [Upload.t()]}} | {:error, %{String.t() => String.t()}}
  def read_fields(socket, fields) do
    results =
      for %{max_files: max, name: name} when max > 0 <- fields, do: {name, read(socket, name)}

    case for {name, {:error, error}} <- results, into: %{}, do: {name, error} do
      errors when errors == %{} ->
        {:ok, for({name, {:ok, files}} <- results, into: %{}, do: {name, files})}

      errors ->
        {:error, errors}
    end
  end

  @doc """
  Saves in the project what `read_fields/2` gives, as sent by the person who is logged in: the
  files by the name of the field. `then` saves what has them. When something cannot be saved,
  nothing is, and the files wait for another try.
  """
  @spec store_fields(
          Socket.t(),
          %{String.t() => [Upload.t()]},
          (%{String.t() => [StoredFile.t()]} -> {:ok, result} | {:error, term()})
        ) :: {:ok, result} | {:error, term()}
        when result: term()
  def store_fields(%{assigns: %{current_scope: scope}}, uploads, then \\ &{:ok, &1}) do
    attrs = %{source: "person", created_by_id: scope.user.id}
    Files.store_all(scope.project.id, uploads, attrs, then)
  end

  @doc """
  One file that arrived, for `:progress` in `allow/4`, when the page saves it at once. An upload is
  not an event, so the policy is checked here. The error is for people.
  """
  @spec take(Socket.t(), UploadEntry.t(), atom(), (Upload.t() -> {:ok, term()} | {:error, term()})) ::
          :ok | {:error, String.t()}
  def take(%{assigns: %{current_scope: scope}} = socket, entry, action, save) do
    result =
      consume_uploaded_entry(socket, entry, fn %{content: content} ->
        {:ok,
         with(
           :ok <- Policy.authorize_and_track(action, scope, scope.organization),
           do: save.(%Upload{name: entry.client_name, content: content})
         )}
      end)

    case result do
      {:ok, _saved} -> :ok
      {:error, problem} when is_binary(problem) -> {:error, "#{entry.client_name} #{problem}."}
      {:error, _forbidden} -> {:error, "Not authorized."}
    end
  end

  @spec clear(Socket.t(), name()) :: Socket.t()
  def clear(socket, name) do
    Enum.reduce(socket.assigns.uploads[name].entries, socket, &cancel_upload(&2, name, &1.ref))
  end

  @spec clear_fields(Socket.t(), [map()]) :: Socket.t()
  def clear_fields(socket, fields) do
    for %{max_files: max, name: name} when max > 0 <- fields, reduce: socket do
      socket -> clear(socket, name)
    end
  end

  @doc """
  The event `cancel_file` of `Components.Shared.FileDrop`. The name comes from the browser, so it is
  compared with the ones that exist.
  """
  @spec cancel(Socket.t(), map()) :: Socket.t()
  def cancel(socket, %{"upload" => name, "ref" => ref}) do
    names =
      for {key, %UploadConfig{entries: entries}} <- socket.assigns.uploads,
          entry <- entries,
          entry.ref == ref,
          do: key

    case Enum.find(names, &(to_string(&1) == name)) do
      nil -> socket
      name -> cancel(socket, name, ref)
    end
  end

  # What already arrived is in the project, so it goes away with the choice
  defp cancel(socket, name, ref) do
    entry = Enum.find(socket.assigns.uploads[name].entries, &(&1.ref == ref))

    if entry.done? do
      consume_uploaded_entry(socket, entry, fn %{content: content} ->
        {:postpone, Files.discard_content(content)}
      end)
    end

    cancel_upload(socket, name, ref)
  end

  # The browser never finishes sending a file with nothing inside
  defp wrong?(upload),
    do: upload.errors != [] or Enum.any?(upload.entries, &(not &1.valid? or &1.client_size == 0))
end

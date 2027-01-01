defmodule BlackboexWeb.ApiLive.Edit.CodeFiles do
  @moduledoc """
  The files that a person adds, renames and deletes in the tab Code. Like a text that changes, it
  happens in `drafts` (`BlackboexWeb.ApiLive.Edit.CodeEditing`), and **Save** makes it true: a new
  file goes together with the code that uses it.

  A hook of `BlackboexWeb.ApiLive.Edit.ChatLive`, which shows `@file_dialog` with `<.file_dialog>`.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [attach_hook: 4]

  alias Blackboex.Apis
  alias BlackboexWeb.ApiLive.Edit.CodeEditing
  alias Phoenix.LiveView.Socket

  @handler "/src/handler.ex"
  @kinds %{"source" => :source, "test" => :test, "doc" => :doc}
  @events ~w(new_file rename_file change_file save_file delete_file)

  @spec on_mount(atom(), map(), map(), Socket.t()) :: {:cont, Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(file_dialog: nil)
     |> attach_hook(:code_files, :handle_event, &handle_event/3)}
  end

  @doc "If a person can rename or delete a file: not the one that answers, nor the generated ones."
  @spec movable?(map()) :: boolean()
  def movable?(%{path: path, read_only: read_only}), do: path != @handler and not read_only

  defp handle_event("close_file", _params, socket),
    do: {:halt, assign(socket, file_dialog: nil)}

  defp handle_event(event, params, %{assigns: assigns} = socket) when event in @events do
    if CodeEditing.writable?(assigns),
      do: {:halt, change(event, params, socket)},
      else: {:halt, socket}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp change("new_file", _params, socket),
    do: show(socket, %{renames: nil, kind: :source, name: ""})

  defp change("rename_file", %{"path" => path}, socket) do
    case movable(socket, path) do
      nil -> socket
      _file -> show(socket, %{renames: path, kind: nil, name: Path.basename(path)})
    end
  end

  defp change("delete_file", %{"path" => path}, socket) do
    case movable(socket, path) do
      nil -> socket
      _file -> socket |> assign(drafts: without(socket.assigns, path)) |> reopen()
    end
  end

  defp change(_event, _params, %{assigns: %{file_dialog: nil}} = socket), do: socket

  defp change("change_file", %{"field" => "kind", "value" => kind}, socket)
       when is_map_key(@kinds, kind),
       do: show(socket, %{socket.assigns.file_dialog | kind: @kinds[kind]})

  defp change("change_file", %{"name" => name}, socket) when is_binary(name),
    do: show(socket, %{socket.assigns.file_dialog | name: name})

  defp change("save_file", %{"name" => name}, %{assigns: assigns} = socket)
       when is_binary(name) do
    dialog = %{assigns.file_dialog | name: name}

    case path(dialog) do
      {:ok, path} when path == dialog.renames ->
        assign(socket, file_dialog: nil)

      {:ok, path} ->
        if taken?(assigns, path), do: refuse(socket, dialog), else: put(socket, dialog, path)

      {:error, reason} ->
        show(socket, dialog, reason)
    end
  end

  defp change(_event, _params, socket), do: socket

  defp put(%{assigns: assigns} = socket, %{renames: nil}, path) do
    drafts = Map.put(assigns.drafts, path, Apis.new_file_text(path))
    socket |> assign(drafts: drafts, file_dialog: nil) |> CodeEditing.open(path)
  end

  defp put(%{assigns: assigns} = socket, %{renames: old}, path) do
    text = CodeEditing.content(assigns.drafts, movable(socket, old))
    drafts = assigns |> without(old) |> Map.put(path, text)
    socket |> assign(drafts: drafts, file_dialog: nil) |> CodeEditing.open(path)
  end

  # A file that was never saved leaves nothing behind
  defp without(%{files: files, drafts: drafts}, path) do
    if Enum.any?(files, &(&1.path == path)),
      do: Map.put(drafts, path, :deleted),
      else: Map.delete(drafts, path)
  end

  defp reopen(%{assigns: %{selected_file: file}} = socket),
    do: CodeEditing.open(socket, file && file.path)

  defp refuse(socket, dialog), do: show(socket, dialog, "There is already a file with this name")

  defp show(socket, dialog, error \\ nil) do
    path =
      case path(dialog) do
        {:ok, path} -> path
        {:error, _reason} -> nil
      end

    assign(socket, file_dialog: Map.merge(dialog, %{path: path, error: error}))
  end

  defp path(%{renames: nil, kind: kind, name: name}), do: Apis.new_file_path(kind, name)
  defp path(%{renames: path, name: name}), do: Apis.renamed_file_path(path, name)

  # The names of two files never differ only in capital letters
  defp taken?(%{files: files, drafts: drafts} = _assigns, path) do
    files
    |> CodeEditing.files(drafts)
    |> Enum.any?(&(String.downcase(&1.path) == String.downcase(path)))
  end

  defp movable(%{assigns: %{files: files, drafts: drafts}}, path) do
    files |> CodeEditing.files(drafts) |> Enum.find(&(&1.path == path and movable?(&1)))
  end
end

defmodule BlackboexWeb.ApiLive.Edit.CodeEditing do
  @moduledoc """
  A person who writes the code of an API, in the tab Code: the changes that are not saved yet, and the
  **Save** that compiles and tests them (`Blackboex.Apis.save_code/3`).

  A hook of `BlackboexWeb.ApiLive.Edit.ChatLive`. `reload/2` shows the code after
  anyone saves it, also when it was a proposal of the AI.
  """

  import Phoenix.Component, only: [assign: 2]

  import Phoenix.LiveView,
    only: [attach_hook: 4, put_flash: 3, start_async: 3]

  alias Blackboex.Apis
  alias Blackboex.Policy
  alias BlackboexWeb.ApiLive.Edit.Helpers
  alias Phoenix.LiveView.Socket

  require Logger

  @handler "/src/handler.ex"

  @spec on_mount(atom(), map(), map(), Socket.t()) :: {:cont, Socket.t()}
  def on_mount(:default, _params, _session, socket) do
    {:cont,
     socket
     |> assign(drafts: %{}, saving_code: false, code_errors: [], preview: true)
     |> attach_hook(:code_editing, :handle_event, &handle_event/3)
     |> attach_hook(:code_saved, :handle_async, &handle_async/3)}
  end

  @doc "The text of a file as the person sees it: what is not saved yet, or what is saved."
  @spec content(map(), map() | nil) :: String.t()
  def content(_drafts, nil), do: ""
  def content(drafts, file), do: Map.get(drafts, file.path, file.content || "")

  @doc "If this person can write now: not while the AI writes, or when its proposal waits for an answer."
  @spec editable?(map()) :: boolean()
  def editable?(%{selected_file: nil}), do: false

  def editable?(assigns) do
    not assigns.selected_file.read_only and not assigns.chat_loading and
      assigns.pending_proposal == nil and not Policy.view_only?(assigns.current_scope)
  end

  @doc "Shows the code, the versions and the checks as they are saved."
  @spec reload(Socket.t(), Apis.Api.t()) :: Socket.t()
  def reload(socket, api) do
    files = Apis.list_files_with_virtual(api)
    selected = socket.assigns.selected_file && socket.assigns.selected_file.path

    assign(socket,
      api: api,
      files: files,
      selected_file: find(files, selected) || find(files, @handler) || List.first(files),
      code: text_of(files, "source"),
      test_code: text_of(files, "test"),
      drafts: changed(socket.assigns.drafts, files),
      versions: Apis.list_versions(api.id),
      validation_report: Helpers.restore_validation_report(api.validation_report),
      test_summary: Helpers.derive_test_summary(api.validation_report)
    )
  end

  @doc "The files of a type, as one text."
  @spec text_of([map()], String.t()) :: String.t()
  def text_of(files, type) do
    files |> Enum.filter(&(&1.file_type == type)) |> Enum.map_join("\n\n", &(&1.content || ""))
  end

  # ── Events ──────────────────────────────────────────────────

  defp handle_event("edit_file", %{"field" => path, "value" => text}, socket)
       when is_binary(text) do
    %{files: files, drafts: drafts} = socket.assigns

    if Enum.any?(files, &(&1.path == path and not &1.read_only)),
      do: {:halt, assign(socket, drafts: drafts |> Map.put(path, text) |> changed(files))},
      else: {:halt, socket}
  end

  defp handle_event("save_code", _params, %{assigns: assigns} = socket) do
    cond do
      assigns.saving_code ->
        {:halt, socket}

      assigns.chat_loading or assigns.pending_proposal != nil ->
        {:halt, put_flash(socket, :error, "Finish the work of the AI before you save.")}

      assigns.drafts == %{} and assigns.api.status != "draft" ->
        {:halt, put_flash(socket, :info, "There is nothing new to save.")}

      true ->
        {:halt, save(socket)}
    end
  end

  defp handle_event("discard_code", _params, socket),
    do: {:halt, assign(socket, drafts: %{}, code_errors: [])}

  defp handle_event("toggle_preview", _params, socket),
    do: {:halt, assign(socket, preview: not socket.assigns.preview)}

  # The AI starts from the files that are saved
  defp handle_event("send_chat", _params, %{assigns: %{drafts: drafts}} = socket)
       when drafts != %{} do
    message = "Save or discard your changes first: the AI works on what is saved."
    {:halt, put_flash(socket, :error, message)}
  end

  defp handle_event(_event, _params, socket), do: {:cont, socket}

  # ── Saving ──────────────────────────────────────────────────

  # Compiling and testing can take seconds
  defp save(%{assigns: %{api: api, drafts: drafts, current_scope: scope}} = socket) do
    files = for {path, content} <- drafts, do: %{path: path, content: content}

    socket
    |> assign(saving_code: true, code_errors: [])
    |> start_async(:save_code, fn -> Apis.save_code(api, files, user_id: scope.user.id) end)
  end

  defp handle_async(:save_code, {:ok, {:ok, %{api: api}}}, socket) do
    {:halt,
     socket
     |> assign(saving_code: false)
     |> reload(api)
     |> put_flash(:info, saved_message(api))}
  end

  defp handle_async(:save_code, {:ok, {:error, {:compilation, errors}}}, socket),
    do: {:halt, assign(socket, saving_code: false, code_errors: errors)}

  defp handle_async(:save_code, failure, socket) do
    Logger.warning("The code of API #{socket.assigns.api.id} was not saved: #{inspect(failure)}")

    {:halt,
     socket |> assign(saving_code: false) |> put_flash(:error, "The code could not be saved.")}
  end

  defp handle_async(_name, _result, socket), do: {:cont, socket}

  defp saved_message(%{status: "published"} = api),
    do: "Saved. The address already answers with the new code" <> tests(api)

  defp saved_message(api), do: "Saved. The code compiles" <> tests(api)

  defp tests(%{validation_report: %{"tests" => "fail"}}),
    do: ", but the tests fail: see Validation."

  defp tests(%{validation_report: %{"tests" => "pass"}}), do: ", and the tests pass."
  defp tests(_api), do: "."

  # What a person writes while the code is being saved is still a change
  defp changed(drafts, files) do
    Map.filter(drafts, fn {path, text} ->
      case find(files, path) do
        nil -> false
        file -> text != (file.content || "")
      end
    end)
  end

  defp find(files, path), do: Enum.find(files, &(&1.path == path))
end

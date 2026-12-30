defmodule BlackboexWeb.KnowledgeLive.Helpers do
  @moduledoc "What the pages of the collections share: finding the one of the URL, and the dialogs."

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import Phoenix.LiveView, only: [push_navigate: 2, put_flash: 3]

  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Collection
  alias BlackboexWeb.Components.Helpers

  @doc "Calls `fun` with the collection of the project, or goes back to the list."
  @spec with_collection(
          Phoenix.LiveView.Socket.t(),
          String.t(),
          (Collection.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def with_collection(socket, id, fun) do
    scope = socket.assigns.current_scope

    case Knowledge.get(scope.project.id, id) do
      nil ->
        socket
        |> put_flash(:error, "Collection not found.")
        |> push_navigate(to: Helpers.project_path(scope, "/knowledge"))

      collection ->
        fun.(collection)
    end
  end

  @doc ~S|"1 document", "12 documents"|
  @spec documents_text(non_neg_integer()) :: String.t()
  def documents_text(1), do: "1 document"
  def documents_text(count), do: "#{count} documents"

  @impl true
  def build_confirm("delete_collection", params) do
    %{
      title: "Delete #{params["name"]}?",
      description:
        "Flows and chats that search in it start to fail. The files and pages of the project stay, and the texts written here go away.",
      variant: :danger,
      confirm_label: "Delete collection",
      event: "delete_collection",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm("delete_document", params) do
    %{
      title: "Take out #{params["name"]}?",
      description:
        "The search does not find it any more. A file or a page stays in the project, and a text written here goes away.",
      variant: :danger,
      confirm_label: "Take out",
      event: "delete_document",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end

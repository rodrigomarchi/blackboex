defmodule BlackboexWeb.InterfaceLive.Helpers do
  @moduledoc """
  What the pages of the forms and of the chats share: the words and icons of each kind, finding
  the one of the URL, its address and its dialogs. The kind comes from the live action.
  """

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView, only: [push_navigate: 2, put_flash: 3]

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias BlackboexWeb.Components.Helpers
  alias BlackboexWeb.Endpoint

  @kinds %{
    "form" => %{
      kind: "form",
      name: "form",
      title: "Forms",
      icon: "hero-clipboard-document-list",
      color: "accent-rose",
      path: "/forms",
      public_path: "/f",
      lead: "Ask people, and a flow does the rest",
      about:
        "Share a link. Each answer starts a flow. These ones come ready, with a table that keeps the answers:",
      from_flow: "The form asks for the fields of its Start step.",
      uses: "answers",
      use: "answer",
      uses_title: "Answers",
      uses_icon: "hero-inbox",
      uses_path: "answers",
      limit: "Answers in one hour, at most"
    },
    "chat" => %{
      kind: "chat",
      name: "chat",
      title: "Chats",
      icon: "hero-chat-bubble-left-right",
      color: "accent-violet",
      path: "/chats",
      public_path: "/c",
      lead: "Talk with people, with AI and your data",
      about:
        "Share a link. Each message starts a flow, and what the flow gives is the reply. These ones come ready:",
      from_flow: "The Start step gets the text of the person in message.",
      uses: "messages",
      use: "message",
      uses_title: "Conversations",
      uses_icon: "hero-chat-bubble-bottom-center-text",
      uses_path: "conversations",
      limit: "Messages in one hour, at most"
    }
  }

  @doc "The words, icons and paths of a kind."
  @spec about(String.t()) :: map()
  def about(kind), do: Map.fetch!(@kinds, kind)

  @doc "Assigns `:about`, and the path of the list as `:base`."
  @spec assign_kind(Phoenix.LiveView.Socket.t()) :: Phoenix.LiveView.Socket.t()
  def assign_kind(socket) do
    kind = if socket.assigns.live_action in [:chats, :new_chat, :chat], do: "chat", else: "form"
    about = about(kind)
    base = Helpers.project_path(socket.assigns.current_scope, about.path)
    assign(socket, about: about, base: base)
  end

  @doc "Calls `fun` with the page of the project, or goes back to the list. After `assign_kind/1`."
  @spec with_interface(
          Phoenix.LiveView.Socket.t(),
          String.t(),
          (Interface.t() -> Phoenix.LiveView.Socket.t())
        ) :: Phoenix.LiveView.Socket.t()
  def with_interface(%{assigns: %{about: about, base: base}} = socket, id, fun) do
    case Interfaces.get(socket.assigns.current_scope.project.id, about.kind, id) do
      nil ->
        socket
        |> put_flash(:error, "#{String.capitalize(about.name)} not found.")
        |> push_navigate(to: base)

      interface ->
        fun.(interface)
    end
  end

  @doc "The public address."
  @spec public_url(Interface.t()) :: String.t()
  def public_url(%{kind: kind, token: token}),
    do: "#{Endpoint.url()}#{about(kind).public_path}/#{token}"

  @doc "What another site needs to show it."
  @spec embed_code(Interface.t()) :: String.t()
  def embed_code(%{token: token}),
    do:
      ~s|<script async src="#{Endpoint.url()}/assets/js/embed.js" data-page="#{token}"></script>|

  @doc "The two pages of one, for `link_tabs`. `uses` is how many answers or conversations it has."
  @spec tabs(String.t(), Interface.t(), non_neg_integer()) :: [map()]
  def tabs(base, %{kind: kind, id: id}, uses) do
    about = about(kind)

    [
      %{key: :design, label: "Design", icon: "hero-paint-brush", path: "#{base}/#{id}"},
      %{
        key: :uses,
        label: about.uses_title,
        icon: about.uses_icon,
        path: "#{base}/#{id}/#{about.uses_path}",
        count: uses
      }
    ]
  end

  @doc "A path with only the parameters that say something: no empty ones, and no first page."
  @spec page_url(String.t(), keyword()) :: String.t()
  def page_url(path, params) do
    params =
      Enum.reject(params, fn {name, value} -> value == nil or {name, value} == {:page, 1} end)

    if params == [], do: path, else: "#{path}?#{URI.encode_query(params)}"
  end

  @impl true
  def build_confirm("delete", params) do
    %{
      title: "Delete #{params["name"]}?",
      description:
        "Its link stops working. The flow stays, and so does all that it did in its history.",
      variant: :danger,
      confirm_label: "Delete",
      event: "delete",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end

defmodule BlackboexWeb.InterfaceLive.Helpers do
  @moduledoc """
  What the pages of the forms and of the chats share: the words and icons of each kind, finding
  the one of the URL, and its address. The kind comes from the live action.
  """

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
    kind = if socket.assigns.live_action in [:chats, :chat], do: "chat", else: "form"
    about = about(kind)
    base = Helpers.project_path(socket.assigns.current_scope, about.path)
    assign(socket, kind: if(kind == "chat", do: :chats, else: :forms), about: about, base: base)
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
end

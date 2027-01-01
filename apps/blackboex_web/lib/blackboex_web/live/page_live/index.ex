defmodule BlackboexWeb.PageLive.Index do
  @moduledoc """
  The pages of a project, one inside the other, in the order that people give them. Dragging a
  page moves it, and so does its menu.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :pages}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.Pages.PageTree
  import BlackboexWeb.Components.Shared.ThingList

  alias Blackboex.Pages
  alias Blackboex.Projects
  alias BlackboexWeb.Components.SidebarTreeComponent
  alias BlackboexWeb.Things

  @impl BlackboexWeb.Hooks.ThingList
  def list(:pages, scope), do: Pages.list_for_project(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def by_hand?, do: true

  @impl BlackboexWeb.Hooks.ThingList
  def details(_found, scope) do
    pages = Pages.list_for_project(scope.project.id)

    %{
      tree: Pages.tree(pages),
      by_id: Map.new(pages, &{&1.id, &1}),
      now: DateTime.utc_now()
    }
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, assign(socket, closed: MapSet.new())}

  @impl Phoenix.LiveView
  def handle_event("toggle", %{"id" => id}, %{assigns: %{closed: closed}} = socket) do
    closed =
      if id in closed, do: MapSet.delete(closed, id), else: MapSet.put(closed, id)

    {:noreply, assign(socket, closed: closed)}
  end

  def handle_event("move_node", %{"node_id" => id, "new_index" => index} = params, socket)
      when is_integer(index) and index >= 0 do
    parent_id = if params["new_parent_id"] != "", do: params["new_parent_id"]
    {moved, socket} = move(socket, id, parent_id, index)
    {:reply, %{moved: moved}, socket}
  end

  def handle_event("step", %{"id" => id, "by" => by}, socket) when by in ~w(up down) do
    case socket.assigns.list.details.by_id[id] do
      nil ->
        {:noreply, socket}

      page ->
        siblings = Pages.siblings(page)
        index = Enum.find_index(siblings, &(&1.id == id)) + if(by == "up", do: -1, else: 1)
        {_moved, socket} = move(socket, id, page.parent_id, max(index, 0))
        {:noreply, socket}
    end
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:body>
        <.page_tree
          :if={@list.view.q == ""}
          list={@list}
          tree={@list.details.tree}
          closed={@closed}
          now={@list.details.now}
        />
        <.found_pages :if={@list.view.q != ""} list={@list} />
      </:body>
    </.thing_list>
    """
  end

  defp move(%{assigns: %{current_scope: scope}} = socket, id, parent_id, index) do
    with true <- Things.can?(:pages, :update, Projects.refresh(scope)),
         %{} = page <- Things.get(:pages, scope, id),
         true <- parent_id == nil or Things.get(:pages, scope, parent_id) != nil,
         {:ok, _page} <- Pages.move_page(page, parent_id, index) do
      send(self(), :refresh_list)
      {true, SidebarTreeComponent.refresh(socket)}
    else
      error -> {false, put_flash(socket, :error, refused(error))}
    end
  end

  defp refused({:error, :max_depth_exceeded}), do: "A page can have only 5 levels."
  defp refused({:error, :circular_reference}), do: "A page does not fit inside itself."
  defp refused(_other), do: "The page could not be moved."
end

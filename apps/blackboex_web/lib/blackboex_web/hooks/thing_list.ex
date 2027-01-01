defmodule BlackboexWeb.Hooks.ThingList do
  @moduledoc """
  A screen that lists things of one kind. The LiveView only says which things there are and how a
  card looks. This hook does the rest: the search, the filter, the order and the page, which are
  in the address, and to rename, move and delete a thing.

      on_mount {BlackboexWeb.Hooks.ThingList, :tables}
      @behaviour BlackboexWeb.Hooks.ThingList

  Without a kind, it is the live action of the route. `@list` has all that `<.thing_list>` and
  `<.thing_card>` need, and `@list.details` is what `c:details/2` gave for the things of the page.
  The screen reads everything again from time to time, so it follows what flows and people do.
  """

  import Phoenix.Component, only: [assign: 2]
  import Phoenix.LiveView

  alias Blackboex.Projects
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Helpers
  alias BlackboexWeb.Components.Shared.Pager
  alias BlackboexWeb.Components.SidebarTreeComponent
  alias BlackboexWeb.Things

  @page_size 24
  @refresh_ms 10_000
  @sorts [{"Last changed", "changed"}, {"Name", "name"}, {"Newest", "new"}]

  @type filter :: %{key: String.t(), label: String.t(), match: (struct() -> boolean())}

  @doc "All the things of the kind, of the project of the scope."
  @callback list(Things.kind(), map()) :: [struct()]

  @doc "What the cards of these things show that is not in the things."
  @callback details([struct()], map()) :: map()

  @doc "Ways to see only some of them."
  @callback filters() :: [filter()]

  @doc "If people put the things in order, and `c:list/2` gives them like that."
  @callback by_hand?() :: boolean()

  @optional_callbacks filters: 0, by_hand?: 0

  @doc "The address of the list with some changes. A change goes back to the first page."
  @spec path(map(), keyword()) :: String.t()
  def path(list, changes) do
    view = Map.merge(%{list.view | page: 1}, Map.new(changes))

    Helpers.with_params(list.base,
      q: view.q,
      show: view.show,
      sort: if(view.sort != "changed", do: view.sort),
      page: view.page
    )
  end

  @spec on_mount(atom(), map(), map(), Phoenix.LiveView.Socket.t()) ::
          {:cont, Phoenix.LiveView.Socket.t()}
  def on_mount(:default, params, session, socket),
    do: on_mount(socket.assigns.live_action, params, session, socket)

  def on_mount(kind, _params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh_list)
    area = Areas.get(kind)
    scope = socket.assigns.current_scope

    list = %{
      kind: kind,
      area: area,
      base: Areas.path(area, scope),
      allowed: Things.allowed(kind, scope),
      sorts: if(by_hand?(socket), do: [], else: @sorts),
      view: %{q: "", show: nil, sort: "changed", page: 1},
      dialog: nil
    }

    {:cont,
     socket
     |> assign(page_title: area.title, list: list)
     |> attach_hook(:list_params, :handle_params, &handle_params/3)
     |> attach_hook(:list_events, :handle_event, &handle_event/3)
     |> attach_hook(:list_refresh, :handle_info, &handle_info/2)}
  end

  defp handle_params(params, _uri, socket) do
    view = %{
      q: text(params["q"]),
      show: known(params["show"], Enum.map(filters(socket), & &1.key)),
      sort: known(params["sort"], Enum.map(@sorts, &elem(&1, 1))) || "changed",
      page: Pager.read_page(params["page"])
    }

    {:cont, socket |> put(view: view) |> load()}
  end

  defp handle_info(:refresh_list, socket), do: {:halt, load(socket)}
  defp handle_info(_message, socket), do: {:cont, socket}

  # ── What the person does ─────────────────────────────────────

  defp handle_event("list:view", params, socket) do
    changes = [q: text(params["q"]), sort: params["sort"]]
    {:halt, push_patch(socket, to: path(socket.assigns.list, changes), replace: true)}
  end

  defp handle_event("list:ask", %{"verb" => verb, "id" => id}, socket)
       when verb in ~w(rename move delete) do
    %{list: list, current_scope: scope} = socket.assigns
    {:halt, with_thing(socket, id, &put(&1, dialog: dialog(verb, list.kind, &2, scope)))}
  end

  defp handle_event(event, _params, socket) when event in ~w(list:close dismiss_confirm),
    do: {:halt, put(socket, dialog: nil)}

  # What they change is what the dialog is about
  defp handle_event(
         "list:rename",
         params,
         %{assigns: %{list: %{dialog: %{verb: :rename}}}} = socket
       ),
       do: {:halt, allowed(socket, :update, &rename(&1, &2, text(params["name"])))}

  defp handle_event(
         "list:delete",
         _params,
         %{assigns: %{list: %{dialog: %{verb: :delete}}}} = socket
       ),
       do: {:halt, allowed(socket, :delete, &delete/2)}

  defp handle_event(
         "list:search",
         %{"search" => search},
         %{assigns: %{list: %{dialog: %{verb: :move} = dialog}}} = socket
       ),
       do: {:halt, put(socket, dialog: %{dialog | search: search})}

  defp handle_event(
         "list:move",
         %{"id" => project_id},
         %{assigns: %{list: %{dialog: %{verb: :move}}}} = socket
       ),
       do: {:halt, allowed(socket, :update, &move(&1, &2, project_id))}

  # The dialog closed before the event arrived
  defp handle_event("list:" <> _late, _params, socket), do: {:halt, socket}
  defp handle_event(_event, _params, socket), do: {:cont, socket}

  defp dialog("rename", _kind, thing, _scope),
    do: %{verb: :rename, id: thing.id, name: Things.name(thing), error: nil}

  defp dialog("move", kind, thing, scope) do
    others =
      scope.organization.id
      |> Projects.list_user_projects(scope.user.id)
      |> Enum.reject(&(&1.id == scope.project.id))

    scopes = Projects.enter_all(scope, others)

    %{
      verb: :move,
      id: thing.id,
      name: Things.name(thing),
      projects: Enum.filter(others, &Things.allowed(kind, scopes[&1.id]).create),
      search: "",
      error: nil
    }
  end

  defp dialog("delete", kind, thing, _scope) do
    %{
      verb: :delete,
      id: thing.id,
      name: Things.name(thing),
      warning: Things.delete_warning(kind, thing)
    }
  end

  defp rename(socket, thing, name) do
    case Things.rename(socket.assigns.list.kind, thing, name) do
      {:ok, _thing} ->
        done(socket, "#{Things.name(thing)} is now #{name}.")

      {:error, %Ecto.Changeset{errors: [{_field, error} | _more]}} ->
        put(socket, dialog: %{socket.assigns.list.dialog | name: name, error: problem(error)})
    end
  end

  defp problem(error), do: "The name #{Helpers.translate_error(error)}."

  # What a person can do is decided in the project that gets it too
  defp move(%{assigns: %{list: list, current_scope: scope}} = socket, thing, project_id) do
    with true <- Things.movable?(list.kind),
         {:ok, there} <- Projects.enter(Projects.refresh(scope), project_id),
         true <- Things.can?(list.kind, :create, there) do
      case Things.move(list.kind, thing, there.project) do
        {:ok, _thing} -> done(socket, "#{Things.name(thing)} is now in #{there.project.name}.")
        {:error, message} -> put(socket, dialog: %{list.dialog | error: message})
      end
    else
      _not_allowed -> refuse(socket)
    end
  end

  # The project that is open can be the one that went away
  defp delete(%{assigns: %{list: %{kind: :projects} = list}} = socket, project) do
    case Things.delete(:projects, project) do
      {:ok, _project} ->
        socket |> put_flash(:info, "#{project.name} deleted.") |> push_navigate(to: list.base)

      {:error, _reason} ->
        put_flash(socket, :error, "It could not be deleted.")
    end
  end

  defp delete(socket, thing) do
    case Things.delete(socket.assigns.list.kind, thing) do
      {:ok, _thing} -> done(socket, "#{Things.name(thing)} deleted.")
      {:error, _reason} -> put_flash(socket, :error, "It could not be deleted.")
    end
  end

  defp done(socket, message),
    do:
      socket
      |> put_flash(:info, message)
      |> put(dialog: nil)
      |> SidebarTreeComponent.refresh()
      |> load()

  # The roles are read again: the page can be open for hours
  defp allowed(%{assigns: %{list: list, current_scope: scope}} = socket, verb, fun) do
    with_thing(socket, list.dialog.id, fn socket, thing ->
      scope = Things.scope_of(list.kind, Projects.refresh(scope), thing)
      if Things.can?(list.kind, verb, scope), do: fun.(socket, thing), else: refuse(socket)
    end)
  end

  defp refuse(socket),
    do: socket |> put(dialog: nil) |> put_flash(:error, "Not authorized.")

  defp with_thing(%{assigns: %{list: list, current_scope: scope}} = socket, id, fun) do
    case Things.get(list.kind, scope, id) do
      nil -> socket |> put_flash(:error, "It is not here any more.") |> put(dialog: nil) |> load()
      thing -> fun.(socket, thing)
    end
  end

  # ── What the screen shows ────────────────────────────────────

  defp load(%{assigns: %{list: %{view: view} = list, current_scope: scope}} = socket) do
    all = socket.view.list(list.kind, scope)
    found = Enum.filter(all, &matches?(&1, String.downcase(view.q)))
    shown = found |> Enum.filter(match(socket, view.show)) |> sort(socket, view.sort)
    size = if by_hand?(socket), do: max(length(shown), 1), else: @page_size
    pages = max(ceil(length(shown) / size), 1)
    page = min(view.page, pages)
    things = Enum.slice(shown, (page - 1) * size, size)

    put(socket,
      empty?: all == [],
      filters: for(filter <- filters(socket), do: count(filter, found)),
      total: length(shown),
      pages: pages,
      view: %{view | page: page},
      things: things,
      details: socket.view.details(things, scope)
    )
  end

  defp count(filter, things),
    do: %{key: filter.key, label: filter.label, count: Enum.count(things, filter.match)}

  defp match(_socket, nil), do: fn _thing -> true end
  defp match(socket, key), do: Enum.find(filters(socket), &(&1.key == key)).match

  defp filters(%{view: view}),
    do: if(function_exported?(view, :filters, 0), do: view.filters(), else: [])

  defp by_hand?(%{view: view}),
    do: function_exported?(view, :by_hand?, 0) and view.by_hand?()

  defp matches?(thing, text) do
    [Things.name(thing), Map.get(thing, :description)]
    |> Enum.any?(&String.contains?(String.downcase(&1 || ""), text))
  end

  defp sort(things, socket, order),
    do: if(by_hand?(socket), do: things, else: sort(things, order))

  defp sort(things, "name"), do: Enum.sort_by(things, &String.downcase(Things.name(&1)))
  defp sort(things, "new"), do: Enum.sort_by(things, & &1.inserted_at, {:desc, DateTime})
  defp sort(things, "changed"), do: Enum.sort_by(things, & &1.updated_at, {:desc, DateTime})

  defp text(text) when is_binary(text), do: text |> String.trim() |> String.slice(0, 100)
  defp text(_missing_or_wrong), do: ""

  defp known(value, values), do: if(value in values, do: value)

  defp put(socket, changes),
    do: assign(socket, list: Map.merge(socket.assigns.list, Map.new(changes)))
end

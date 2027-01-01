defmodule BlackboexWeb.Things do
  @moduledoc """
  The things that people make, all with the same verbs: get, rename, move and delete.
  The screens of the lists use them without knowing what each thing is. A kind is the key of its
  area in `BlackboexWeb.Areas`.

  They do not check who asks: `BlackboexWeb.Hooks.ThingList` does, with `policy/2`.
  """

  alias Blackboex.Apis
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Knowledge
  alias Blackboex.Pages
  alias Blackboex.Playgrounds
  alias Blackboex.Policy
  alias Blackboex.Projects
  alias Blackboex.Tables
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Helpers

  @type kind ::
          :projects
          | :flows
          | :apis
          | :playgrounds
          | :pages
          | :forms
          | :chats
          | :tables
          | :knowledge
  @type thing :: struct()
  @type verb :: :create | :update | :delete

  @doc "All the things of a kind that the person of the scope can enter."
  @spec list(kind(), map()) :: [thing()]
  def list(:projects, scope),
    do: Projects.list_user_projects(scope.organization.id, scope.user.id)

  def list(:flows, scope), do: Flows.list_for_project(scope.project.id)
  def list(:apis, scope), do: Apis.list_for_project(scope.project.id)
  def list(:playgrounds, scope), do: Playgrounds.list_for_project(scope.project.id)
  def list(:pages, scope), do: Pages.list_for_project(scope.project.id)
  def list(:forms, scope), do: Interfaces.list(scope.project.id, "form")
  def list(:chats, scope), do: Interfaces.list(scope.project.id, "chat")
  def list(:tables, scope), do: Tables.list(scope.project.id)
  def list(:knowledge, scope), do: Knowledge.list(scope.project.id)

  @doc "One thing of the project of the scope. For a project, one of its organization."
  @spec get(kind(), map(), String.t()) :: thing() | nil
  def get(kind, scope, id) when kind in [:projects, :flows, :apis, :playgrounds, :pages] do
    case Ecto.UUID.cast(id) do
      {:ok, id} -> by_id(kind, scope, id)
      :error -> nil
    end
  end

  def get(:forms, scope, id), do: Interfaces.get(scope.project.id, "form", id)
  def get(:chats, scope, id), do: Interfaces.get(scope.project.id, "chat", id)
  def get(:tables, scope, id), do: Tables.get(scope.project.id, id)
  def get(:knowledge, scope, id), do: Knowledge.get(scope.project.id, id)

  defp by_id(:flows, scope, id), do: Flows.get_project_flow(scope.project.id, id)
  defp by_id(:apis, scope, id), do: Apis.get_project_api(scope.project.id, id)
  defp by_id(:playgrounds, scope, id), do: Playgrounds.get_playground(scope.project.id, id)
  defp by_id(:pages, scope, id), do: Pages.get_page(scope.project.id, id)
  defp by_id(:projects, scope, id), do: Projects.get_project(scope.organization.id, id)

  @spec name(thing()) :: String.t()
  def name(%{title: title}), do: title
  def name(%{name: name}), do: name

  @doc "Where a thing opens. `base` is the address of its area."
  @spec path(kind(), String.t(), thing()) :: String.t()
  def path(:flows, base, flow), do: "#{base}/#{flow.id}/edit"
  def path(:apis, base, api), do: "#{base}/#{api.slug}/edit/chat"
  def path(:playgrounds, base, playground), do: "#{base}/#{playground.slug}/edit"
  def path(:projects, base, project), do: "#{base}/#{project.slug}"

  def path(:pages, base, page),
    do: String.replace_suffix(base, Areas.get(:pages).path, Helpers.page_path(page))

  def path(_kind, base, thing), do: "#{base}/#{thing.id}"

  @spec rename(kind(), thing(), String.t()) ::
          {:ok, thing()} | {:error, Ecto.Changeset.t()}
  def rename(kind, interface, name) when kind in [:forms, :chats],
    do: Interfaces.update(interface, %{title: name})

  def rename(:projects, project, name), do: Projects.update_project(project, %{name: name})
  def rename(:flows, flow, name), do: Flows.update_flow(flow, %{name: name})
  def rename(:apis, api, name), do: Apis.update_api(api, %{name: name})

  def rename(:playgrounds, playground, name),
    do: Playgrounds.update_playground(playground, %{name: name})

  def rename(:pages, page, name), do: Pages.update_page(page, %{title: name})
  def rename(:tables, table, name), do: Tables.update(table, %{name: name})
  def rename(:knowledge, collection, name), do: Knowledge.update(collection, %{name: name})

  @spec delete(kind(), thing()) :: {:ok, thing()} | {:error, term()}
  def delete(kind, interface) when kind in [:forms, :chats], do: Interfaces.delete(interface)
  def delete(:projects, project), do: Projects.delete_project(project)
  def delete(:flows, flow), do: Flows.delete_flow(flow)
  def delete(:apis, api), do: Apis.delete_api(api)
  def delete(:playgrounds, playground), do: Playgrounds.delete_playground(playground)
  def delete(:pages, page), do: Pages.delete_page(page)
  def delete(:tables, table), do: Tables.delete(table)
  def delete(:knowledge, collection), do: Knowledge.delete(collection)

  @movable [:flows, :apis, :playgrounds]

  @doc "If the things of a kind can go to another project."
  @spec movable?(kind()) :: boolean()
  def movable?(kind), do: kind in @movable

  @doc "Takes a thing to another project. An error is a text for the person."
  @spec move(kind(), thing(), Projects.Project.t()) :: {:ok, thing()} | {:error, String.t()}
  def move(kind, thing, project) when kind in @movable do
    case to_project(kind, thing, project.id) do
      {:ok, thing} -> {:ok, thing}
      {:error, :connected} -> {:error, connected(kind)}
      {:error, _reason} -> {:error, "It could not be moved."}
    end
  end

  defp to_project(:flows, flow, id), do: Flows.move_flow(flow, id)
  defp to_project(:apis, api, id), do: Apis.move_api(api, id)
  defp to_project(:playgrounds, playground, id), do: Playgrounds.move_playground(playground, id)

  defp connected(:flows),
    do:
      "It works together with other things of this project. Choose Copy, which takes all of them."

  defp connected(:apis),
    do: "A flow of this project uses it. Copy that flow, and the API goes with it."

  @doc "What goes away with a thing, and what stops working."
  @spec delete_warning(kind(), thing()) :: String.t()
  def delete_warning(:projects, project) do
    inside = Projects.contents([project])[project.id] || %{}

    case for area <- Areas.project(), count = inside[area.key], do: Areas.count(area, count) do
      [] ->
        "It is empty, so nothing else goes away."

      parts ->
        "All that is in it goes away too, and there is no way back: #{Enum.join(parts, ", ")}."
    end
  end

  def delete_warning(:flows, _flow),
    do:
      "Its forms, chats, schedules and history go away too, and there is no way back. Its webhook stops answering."

  def delete_warning(:apis, _api),
    do: "Its address stops answering, and there is no way back. Flows that call it start to fail."

  def delete_warning(:playgrounds, _playground),
    do: "Its code and its runs go away, and there is no way back."

  def delete_warning(:pages, _page),
    do: "There is no way back. The pages inside it go to the top of the list."

  def delete_warning(kind, _interface) when kind in [:forms, :chats],
    do: "Its link stops working. The flow stays, and so does all that it did in its history."

  def delete_warning(:tables, table) do
    rows =
      case Tables.count_rows(table) do
        {:ok, 1} -> "Its 1 row goes away too"
        {:ok, count} -> "Its #{count} rows go away too"
      end

    "#{rows}, and there is no way back. Flows and APIs that use this table start to fail."
  end

  def delete_warning(:knowledge, _collection),
    do:
      "Flows and chats that search in it start to fail. The files and pages of the project stay, and the texts written here go away."

  @doc "The scope that decides about a thing. What people do with a project depends on their role in it."
  @spec scope_of(kind(), map(), thing()) :: map()
  def scope_of(:projects, scope, project) do
    case Projects.enter(scope, project) do
      {:ok, inside} -> inside
      {:error, :forbidden} -> %{scope | membership: nil, project_membership: nil}
    end
  end

  def scope_of(_kind, scope, _thing), do: scope

  @doc "If the person of the scope can do this to the things of a kind, in the project of the scope."
  @spec can?(kind(), verb(), map()) :: boolean()
  def can?(kind, verb, scope),
    do: Policy.authorize_and_track(policy(kind, verb), scope, scope.organization) == :ok

  @doc "What each person can do with a kind, to show only the buttons that work."
  @spec allowed(kind(), map()) :: %{verb() => boolean()}
  def allowed(kind, scope) do
    Map.new([:create, :update, :delete], fn verb ->
      {verb, Policy.authorize?(policy(kind, verb), scope, scope.organization)}
    end)
  end

  # A form or a chat is another way to start a flow, so who edits the flow also decides about it
  defp policy(kind, :create) when kind in [:forms, :chats], do: :flow_create
  defp policy(kind, _verb) when kind in [:forms, :chats], do: :flow_update

  defp policy(:projects, verb),
    do: pick(verb, [:project_create, :project_update, :project_delete])

  defp policy(:flows, verb), do: pick(verb, [:flow_create, :flow_update, :flow_delete])
  defp policy(:apis, verb), do: pick(verb, [:api_create, :api_update, :api_delete])

  defp policy(:playgrounds, verb),
    do: pick(verb, [:playground_create, :playground_update, :playground_delete])

  defp policy(:pages, verb), do: pick(verb, [:page_create, :page_update, :page_delete])
  defp policy(:tables, verb), do: pick(verb, [:table_create, :table_update, :table_delete])

  defp policy(:knowledge, verb),
    do: pick(verb, [:knowledge_create, :knowledge_update, :knowledge_delete])

  defp pick(:create, [action, _update, _delete]), do: action
  defp pick(:update, [_create, action, _delete]), do: action
  defp pick(:delete, [_create, _update, action]), do: action
end

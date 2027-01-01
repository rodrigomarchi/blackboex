defmodule BlackboexWeb.Things do
  @moduledoc """
  The things that people make in a project, all with the same verbs: get, rename, move and delete.
  The screens of the lists use them without knowing what each thing is. A kind is the key of its
  area in `BlackboexWeb.Areas`.

  They do not check who asks: `BlackboexWeb.Hooks.ThingList` does, with `policy/2`.
  """

  alias Blackboex.Interfaces
  alias Blackboex.Knowledge
  alias Blackboex.Policy
  alias Blackboex.Tables

  @type kind :: :forms | :chats | :tables | :knowledge
  @type thing :: struct()
  @type verb :: :create | :update | :delete

  @doc "One thing of the project of the scope."
  @spec get(kind(), map(), String.t()) :: thing() | nil
  def get(:forms, scope, id), do: Interfaces.get(scope.project.id, "form", id)
  def get(:chats, scope, id), do: Interfaces.get(scope.project.id, "chat", id)
  def get(:tables, scope, id), do: Tables.get(scope.project.id, id)
  def get(:knowledge, scope, id), do: Knowledge.get(scope.project.id, id)

  @spec name(thing()) :: String.t()
  def name(%{title: title}), do: title
  def name(%{name: name}), do: name

  @doc "An error is the changeset, or a text for the person."
  @spec rename(kind(), thing(), String.t()) ::
          {:ok, thing()} | {:error, Ecto.Changeset.t()}
  def rename(kind, interface, name) when kind in [:forms, :chats],
    do: Interfaces.update(interface, %{title: name})

  def rename(:tables, table, name), do: Tables.update(table, %{name: name})
  def rename(:knowledge, collection, name), do: Knowledge.update(collection, %{name: name})

  @spec delete(kind(), thing()) :: {:ok, thing()} | {:error, term()}
  def delete(kind, interface) when kind in [:forms, :chats], do: Interfaces.delete(interface)
  def delete(:tables, table), do: Tables.delete(table)
  def delete(:knowledge, collection), do: Knowledge.delete(collection)

  @doc "What goes away with a thing, and what stops working."
  @spec delete_warning(kind(), thing()) :: String.t()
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
  defp policy(:tables, :create), do: :table_create
  defp policy(:tables, :update), do: :table_update
  defp policy(:tables, :delete), do: :table_delete
  defp policy(:knowledge, :create), do: :knowledge_create
  defp policy(:knowledge, :update), do: :knowledge_update
  defp policy(:knowledge, :delete), do: :knowledge_delete
end

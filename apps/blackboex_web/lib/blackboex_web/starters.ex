defmodule BlackboexWeb.Starters do
  @moduledoc """
  The ways to start a thing of each kind: what an empty list and `/new` show. `/new/<id>` makes
  the thing from one of them, and `blank` is the one from nothing. The tables and the collections
  have their own screen for that step, and the others only need a name (`create/4`).
  """

  alias Blackboex.Interfaces
  alias BlackboexWeb.KnowledgeLive
  alias BlackboexWeb.TableLive
  alias BlackboexWeb.Things

  @type starter :: %{
          required(:id) => String.t(),
          required(:name) => String.t(),
          required(:about) => String.t(),
          required(:icon) => String.t(),
          required(:color) => String.t(),
          optional(atom()) => term()
        }

  @about %{
    forms: %{
      lead: "Ask people, and a flow does the rest",
      text:
        "Share a link. Each answer starts a flow. These ones come ready, with a table that keeps the answers:"
    },
    chats: %{
      lead: "Talk with people, with AI and your data",
      text:
        "Share a link. Each message starts a flow, and what the flow gives is the reply. These ones come ready:"
    },
    tables: %{
      lead: "Keep data in your project",
      text:
        "Flows, agents and APIs read and write the same tables, and you see every row here. Pick a starting point:"
    },
    knowledge: %{
      lead: "Answers that come from your documents",
      text:
        "Put files, pages and texts together. Chats and flows search in them, and each answer says which document it used. What are yours about?"
    }
  }

  @doc "What the things of a kind are for, for who has none."
  @spec about(Things.kind()) :: %{lead: String.t(), text: String.t()}
  def about(kind), do: Map.fetch!(@about, kind)

  @spec all(Things.kind()) :: [starter()]
  def all(:forms), do: Enum.map(Interfaces.starters("form"), &from_domain/1)
  def all(:chats), do: Enum.map(Interfaces.starters("chat"), &from_domain/1)

  def all(:tables) do
    Enum.map(TableLive.Starters.all(), &from_domain/1) ++
      [blank("Your own columns", "Choose the name and the type of each one")]
  end

  def all(:knowledge) do
    KnowledgeLive.Starters.all() ++
      [blank("Something else", "Any documents that belong together")]
  end

  @spec get(Things.kind(), String.t()) :: starter() | nil
  def get(kind, id), do: Enum.find(all(kind), &(&1.id == id))

  @doc "Makes the thing, with the name that the person wrote."
  @spec create(Things.kind(), map(), String.t(), String.t()) ::
          {:ok, Things.thing()} | {:error, term()}
  def create(:forms, scope, id, name), do: interface(scope, "form", id, name)
  def create(:chats, scope, id, name), do: interface(scope, "chat", id, name)

  defp interface(scope, kind, id, name),
    do: Interfaces.create_from_starter(scope.project, scope.user, kind, id, %{name: name})

  defp from_domain(starter), do: Map.put(starter, :about, starter.description)

  defp blank(name, about),
    do: %{id: "blank", name: name, about: about, icon: "hero-plus", color: "primary"}
end

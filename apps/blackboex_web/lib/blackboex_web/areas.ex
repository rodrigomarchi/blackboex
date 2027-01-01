defmodule BlackboexWeb.Areas do
  @moduledoc """
  The areas of the product: the name, icon, color and address of each one. The menu, the headers
  and the lists read them here, so an area looks the same everywhere.

  An area that is a list of things has `:one`, the name of one of them, and its key is the kind of
  thing of `BlackboexWeb.Things`.
  """

  alias BlackboexWeb.Components.Helpers

  @type t :: %{
          key: atom(),
          group: String.t() | nil,
          title: String.t(),
          one: String.t() | nil,
          icon: String.t(),
          color: String.t(),
          path: String.t()
        }

  @project [
    %{
      key: :flows,
      group: "Build",
      title: "Flows",
      one: "flow",
      icon: "hero-arrow-path",
      color: "accent-violet",
      path: "/flows"
    },
    %{
      key: :apis,
      group: "Build",
      title: "APIs",
      one: "API",
      icon: "hero-cube",
      color: "accent-blue",
      path: "/apis"
    },
    %{
      key: :playgrounds,
      group: "Build",
      title: "Playgrounds",
      one: "playground",
      icon: "hero-code-bracket",
      color: "accent-emerald",
      path: "/playgrounds"
    },
    %{
      key: :pages,
      group: "Build",
      title: "Pages",
      one: "page",
      icon: "hero-document-text",
      color: "accent-sky",
      path: "/pages"
    },
    %{
      key: :forms,
      group: "People",
      title: "Forms",
      one: "form",
      icon: "hero-clipboard-document-list",
      color: "accent-rose",
      path: "/forms"
    },
    %{
      key: :chats,
      group: "People",
      title: "Chats",
      one: "chat",
      icon: "hero-chat-bubble-left-right",
      color: "accent-violet",
      path: "/chats"
    },
    %{
      key: :approvals,
      group: "People",
      title: "Approvals",
      one: nil,
      icon: "hero-hand-raised",
      color: "accent-sky",
      path: "/approvals"
    },
    %{
      key: :tables,
      group: "Data",
      title: "Tables",
      one: "table",
      icon: "hero-table-cells",
      color: "accent-teal",
      path: "/tables"
    },
    %{
      key: :knowledge,
      group: "Data",
      title: "Knowledge",
      one: "collection",
      icon: "hero-book-open",
      color: "accent-amber",
      path: "/knowledge"
    },
    %{
      key: :files,
      group: "Data",
      title: "Files",
      one: nil,
      icon: "hero-paper-clip",
      color: "accent-emerald",
      path: "/files"
    },
    %{
      key: :schedules,
      group: "Run",
      title: "Schedules",
      one: nil,
      icon: "hero-calendar-days",
      color: "accent-cyan",
      path: "/schedules"
    }
  ]

  @by_key Map.new(@project, &{&1.key, &1})

  @doc "The areas of a project, in the order of the menu."
  @spec project() :: [t()]
  def project, do: @project

  @spec get(atom()) :: t()
  def get(key), do: Map.fetch!(@by_key, key)

  @doc ~S|Its name inside a sentence: "tables", "APIs".|
  @spec many(t()) :: String.t()
  def many(%{title: "APIs"}), do: "APIs"
  def many(%{title: title}), do: String.downcase(title)

  @doc "The address of an area in the project of the scope."
  @spec path(t(), map()) :: String.t()
  def path(area, scope), do: Helpers.project_path(scope, area.path)
end

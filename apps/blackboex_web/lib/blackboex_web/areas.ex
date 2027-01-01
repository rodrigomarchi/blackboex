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
      key: :overview,
      group: nil,
      title: "Overview",
      one: nil,
      icon: "hero-home",
      color: "accent-blue",
      path: ""
    },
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
    },
    %{
      key: :usage,
      group: "Run",
      title: "Usage",
      one: nil,
      icon: "hero-chart-bar",
      color: "accent-emerald",
      path: "/usage"
    },
    %{
      key: :settings,
      group: nil,
      title: "Settings",
      one: nil,
      icon: "hero-cog-6-tooth",
      color: "accent-blue",
      path: "/settings"
    }
  ]

  @organization [
    %{
      key: :projects,
      group: nil,
      title: "Projects",
      one: "project",
      icon: "hero-folder",
      color: "primary",
      path: "/projects"
    },
    %{
      key: :org_usage,
      group: nil,
      title: "Usage",
      one: nil,
      icon: "hero-chart-bar",
      color: "accent-emerald",
      path: "/usage"
    },
    %{
      key: :members,
      group: nil,
      title: "Members",
      one: nil,
      icon: "hero-user-group",
      color: "accent-blue",
      path: "/members"
    },
    %{
      key: :activity,
      group: nil,
      title: "Activity",
      one: nil,
      icon: "hero-queue-list",
      color: "accent-sky",
      path: "/activity"
    },
    %{
      key: :org_settings,
      group: nil,
      title: "Settings",
      one: nil,
      icon: "hero-cog-6-tooth",
      color: "accent-blue",
      path: "/settings"
    }
  ]

  @by_key Map.new(@project ++ @organization, &{&1.key, &1})
  @of_organization Enum.map(@organization, & &1.key)

  @doc "The areas of a project, in the order of the menu."
  @spec project() :: [t()]
  def project, do: @project

  @doc "The areas of an organization, in the order of the menu."
  @spec organization() :: [t()]
  def organization, do: @organization

  @doc "The area that the screen of a path is in."
  @spec current([t()], String.t() | nil) :: t() | nil
  def current(_areas, nil), do: nil

  def current(areas, path) do
    screen = String.trim_trailing(Helpers.screen(path), "/")
    Enum.find(areas, &(screen == &1.path or (&1.path != "" and below?(screen, &1.path))))
  end

  defp below?(screen, path), do: String.starts_with?(screen, path <> "/")

  @spec get(atom()) :: t()
  def get(key), do: Map.fetch!(@by_key, key)

  @doc ~S|Its name inside a sentence: "tables", "APIs".|
  @spec many(t()) :: String.t()
  def many(%{title: "APIs"}), do: "APIs"
  def many(%{title: title}), do: String.downcase(title)

  @doc ~S|Some of them: "1 flow", "3 APIs". An area without a name for one has its title.|
  @spec count(t(), non_neg_integer()) :: String.t()
  def count(%{one: one}, 1) when is_binary(one), do: "1 #{one}"
  def count(%{key: :files}, 1), do: "1 file"
  def count(%{key: :schedules}, 1), do: "1 schedule"
  def count(%{key: :approvals}, 1), do: "1 approval"
  def count(%{key: :knowledge}, count), do: "#{count} collections"
  def count(area, count), do: "#{count} #{many(area)}"

  @doc """
  The address of a screen that is known by the end of it, as `/tables` or `/members`: in the
  project, unless only the organization has it.
  """
  @spec screen_path(String.t(), map()) :: String.t()
  def screen_path(screen, scope) do
    if current(@project, screen) == nil and current(@organization, screen) != nil,
      do: Helpers.org_path(scope, screen),
      else: Helpers.project_path(scope, screen)
  end

  @doc "The address of an area in the project of the scope, or in its organization."
  @spec path(t(), map()) :: String.t()
  def path(%{key: key} = area, scope) when key in @of_organization,
    do: Helpers.org_path(scope, area.path)

  def path(area, scope), do: Helpers.project_path(scope, area.path)
end

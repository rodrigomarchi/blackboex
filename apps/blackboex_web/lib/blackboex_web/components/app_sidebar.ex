defmodule BlackboexWeb.Components.AppSidebar do
  @moduledoc """
  The menu of the app. Inside a project it has the areas of the project, in groups, and outside it
  has the areas of the organization. They come from `BlackboexWeb.Areas`.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.ViewOnly

  alias Blackboex.Policy
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Components.Shared.ThingSwitcher

  attr :id, :string, required: true
  attr :current_scope, :map, default: nil
  attr :current_path, :string, default: nil
  attr :pending_approvals, :integer, default: nil, doc: "how many wait for a person"

  @spec sidebar(map()) :: Phoenix.LiveView.Rendered.t()
  def sidebar(assigns) do
    areas = areas(assigns.current_scope)
    current = Areas.current(areas, assigns.current_path)

    assigns =
      assign(assigns,
        scope: assigns.current_scope,
        groups: Enum.chunk_by(areas, & &1.group),
        current: current && current.key
      )

    ~H"""
    <aside
      id={@id}
      class="relative z-40 flex w-full shrink-0 flex-col bg-card text-card-foreground md:w-60 md:border-r"
    >
      <.link
        navigate={home(@scope)}
        class="hidden h-12 shrink-0 items-center gap-2.5 border-b px-4 md:flex"
      >
        <.logo_icon class="size-6 shrink-0" />
        <span class="text-sm font-bold tracking-tight">BlackBoex</span>
      </.link>

      <div :if={in_organization?(@scope)} class="p-3">
        <.live_component
          module={ThingSwitcher}
          id={"#{@id}-switcher"}
          kind={:projects}
          thing={@scope.project}
          scope={@scope}
          area={Areas.get(:projects)}
          base={org_path(@scope, "/projects")}
          path={@current_path}
        />
        <.view_only scope={@scope} class="mt-2" />
      </div>

      <nav class="flex-1 space-y-3 px-3 pb-4 md:overflow-y-auto" aria-label="Main">
        <div :for={[first | _] = areas <- @groups}>
          <p :if={first.group} class="mb-1 px-2.5 text-2xs font-medium text-muted-foreground">
            {first.group}
          </p>
          <ul class="space-y-0.5">
            <li :for={area <- areas}>
              <.link
                navigate={Areas.path(area, @scope)}
                aria-current={if area.key == @current, do: "page"}
                data-area={area.key}
                class={[
                  "flex items-center gap-2.5 rounded-md px-2.5 py-1.5 text-sm transition-colors md:py-1",
                  "focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring",
                  if(area.key == @current,
                    do: "bg-accent font-medium text-foreground",
                    else: "text-muted-foreground hover:bg-accent/60 hover:text-foreground"
                  )
                ]}
              >
                <.icon name={area.icon} class={["size-4 shrink-0", "text-#{area.color}"]} />
                <span class="flex-1">{area.title}</span>
                <span
                  :if={area.key == :approvals && (@pending_approvals || 0) > 0}
                  class="rounded-full bg-accent-amber/15 px-1.5 text-2xs font-semibold tabular-nums text-accent-amber"
                  title={"#{@pending_approvals} waiting for a decision"}
                  data-role="sidebar-count"
                >
                  {@pending_approvals}
                </span>
              </.link>
            </li>
          </ul>
        </div>
      </nav>

      <div class="border-t p-3">
        <.link
          :if={in_organization?(@scope)}
          href={guide_path(@scope, @current_path)}
          title="How this screen works"
          data-testid="guide-link"
          class="flex items-center gap-2.5 rounded-md px-2.5 py-1.5 text-sm text-muted-foreground hover:bg-accent/60 hover:text-foreground"
        >
          <.icon name="hero-book-open" class="size-4 text-accent-blue" /> Guide
        </.link>
        <div :if={@scope && @scope.user} class="mt-1 flex items-center gap-1">
          <.link
            navigate={~p"/users/settings"}
            title="Your account"
            data-testid="account-link"
            class="flex min-w-0 flex-1 items-center gap-2.5 rounded-md px-1.5 py-1 text-xs text-muted-foreground hover:bg-accent/60 hover:text-foreground"
          >
            <span class="flex size-6 shrink-0 items-center justify-center rounded-full bg-accent font-medium text-foreground">
              {@scope.user.email |> String.first() |> String.upcase()}
            </span>
            <span class="truncate">{@scope.user.email}</span>
          </.link>
          <.link
            href={~p"/users/log-out"}
            method="delete"
            title="Log out"
            aria-label="Log out"
            class="rounded-md p-1.5 text-muted-foreground hover:bg-accent/60 hover:text-foreground"
          >
            <.icon name="hero-arrow-right-on-rectangle" class="size-4" />
          </.link>
        </div>
      </div>
    </aside>
    """
  end

  defp areas(%{organization: nil}), do: []
  defp areas(nil), do: []

  defp areas(%{project: nil} = scope) do
    audit? = Policy.authorize?(:organization_audit, scope, scope.organization)
    Enum.filter(Areas.organization(), &(&1.key != :activity or audit?))
  end

  defp areas(_scope), do: Areas.project()

  defp in_organization?(scope), do: scope != nil and scope.organization != nil

  defp home(%{organization: %{}} = scope), do: org_path(scope, "/projects")
  defp home(_scope), do: "/"
end

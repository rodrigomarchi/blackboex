defmodule BlackboexWeb.Components.AppSidebar do
  @moduledoc """
  Vertical sidebar navigation component for the app layout.

  Always renders fully expanded — there is no collapse/expand behaviour.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.OrgProjectSwitcher

  alias BlackboexWeb.Components.SidebarTreeComponent

  @doc """
  Renders the sidebar navigation.

  ## Attrs

    * `current_scope` — the current scope with organization and project
    * `current_path` — the current URL path for active state detection
    * `id` — sidebar element ID
  """
  attr :current_scope, :map, default: nil
  attr :current_path, :string, default: nil
  attr :id, :string, default: "app-sidebar"

  @spec sidebar(map()) :: Phoenix.LiveView.Rendered.t()
  def sidebar(assigns) do
    ~H"""
    <aside
      id={@id}
      class="relative flex w-60 shrink-0 flex-col border-r bg-card text-card-foreground"
    >
      <div class="flex items-center gap-2.5 px-4 py-3 border-b">
        <.logo_icon class="h-6 w-6 shrink-0" />
        <span class="flex-1 text-sm font-bold tracking-tight truncate">BlackBoex</span>
      </div>

      <div :if={scoped?(@current_scope)} class="border-b">
        <div class="px-3 py-2.5">
          <.org_project_switcher current_scope={@current_scope} />
        </div>
      </div>

      <nav class="flex-1 overflow-y-auto py-2">
        <.live_component
          module={SidebarTreeComponent}
          id={"#{@id}-tree"}
          current_scope={@current_scope}
          current_path={@current_path}
        />
      </nav>

      <div class="border-t py-2">
        <div :if={scoped?(@current_scope)} class="px-2">
          <.link
            href={guide_path(@current_scope, @current_path)}
            title="How this screen works"
            data-testid="guide-link"
            class="flex items-center gap-2 rounded-md px-3 py-1.5 text-sm text-muted-foreground hover:bg-accent hover:text-accent-foreground"
          >
            <.icon name="hero-book-open" class="size-4 text-accent-blue" />
            <span>Guide</span>
          </.link>
        </div>
        <%= if @current_scope && @current_scope.user do %>
          <div class="mt-2 px-2 flex items-center gap-2">
            <div class="flex h-8 w-8 shrink-0 items-center justify-center rounded-full bg-accent text-xs font-medium">
              {String.first(@current_scope.user.email) |> String.upcase()}
            </div>
            <span class="min-w-0 flex-1 truncate text-xs text-muted-foreground">
              {@current_scope.user.email}
            </span>
          </div>
          <div class="mt-1 px-2">
            <.link
              href="/users/log-out"
              method="delete"
              class="flex items-center gap-2 rounded-md px-3 py-1.5 text-sm text-muted-foreground hover:bg-accent hover:text-accent-foreground"
            >
              <.icon name="hero-arrow-right-on-rectangle" class="size-4" />
              <span>Log out</span>
            </.link>
          </div>
        <% end %>
      </div>
    </aside>
    """
  end

  defp scoped?(nil), do: false
  defp scoped?(%{organization: nil}), do: false
  defp scoped?(%{organization: _org}), do: true
end

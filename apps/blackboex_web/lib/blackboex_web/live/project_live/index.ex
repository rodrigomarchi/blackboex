defmodule BlackboexWeb.ProjectLive.Index do
  @moduledoc "The projects of an organization: what is inside each one, what waits and what failed."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :projects}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList

  alias Blackboex.Projects
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Things

  @shown 8

  @impl BlackboexWeb.Hooks.ThingList
  def list(:projects, scope),
    do: Projects.list_user_projects(scope.organization.id, scope.user.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(projects, scope) do
    scopes = Projects.enter_all(scope, projects)

    %{
      inside: Projects.contents(projects),
      allowed: Map.new(scopes, fn {id, scope} -> {id, Things.allowed(:projects, scope)} end)
    }
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={project}>
        <.thing_card
          list={@list}
          thing={project}
          allowed={@list.details.allowed[project.id]}
        >
          <:preview><.project_picture inside={inside(@list, project)} /></:preview>
          <:subtitle>{project.description || summary(inside(@list, project))}</:subtitle>
          <:menu>
            <.menu_item
              :if={@list.details.allowed[project.id].update}
              icon="hero-cog-6-tooth-mini"
              navigate={"#{@list.base}/#{project.slug}/settings/general"}
            >
              Settings
            </.menu_item>
          </:menu>
          <:footer>
            <.attention
              :if={inside(@list, project)[:approvals]}
              navigate={"#{@list.base}/#{project.slug}/approvals"}
              icon="hero-hand-raised-mini"
              color="text-accent-amber"
              role="waiting"
            >
              {inside(@list, project).approvals} waiting for a decision
            </.attention>
            <.attention
              :if={inside(@list, project)[:failed]}
              navigate={"#{@list.base}/#{project.slug}/flows"}
              icon="hero-exclamation-triangle-mini"
              color="text-destructive"
              role="failed"
            >
              {inside(@list, project).failed} failed today
            </.attention>
            <span
              :if={!inside(@list, project)[:approvals] && !inside(@list, project)[:failed]}
              class="inline-flex items-center gap-1"
            >
              <.icon name="hero-check-circle-mini" class="size-3.5 text-accent-emerald" />
              Nothing needs you
            </span>
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end

  attr :inside, :map, required: true

  defp project_picture(assigns) do
    areas = for area <- Areas.project(), area.key != :approvals, do: area
    assigns = assign(assigns, :areas, Enum.take(areas, @shown))

    ~H"""
    <div class="grid w-full max-w-72 translate-y-2 grid-cols-4 gap-1.5 self-end rounded-t-lg border border-b-0 bg-card p-2.5 shadow-lg">
      <span
        :for={area <- @areas}
        title={Areas.count(area, @inside[area.key] || 0)}
        class={[
          "flex items-center justify-center gap-1 rounded-md bg-muted/40 py-1.5 text-xs tabular-nums",
          !@inside[area.key] && "opacity-40"
        ]}
      >
        <.icon name={area.icon} class={"size-3.5 text-#{area.color}"} />
        {@inside[area.key] || 0}
      </span>
    </div>
    """
  end

  attr :navigate, :string, required: true
  attr :icon, :string, required: true
  attr :color, :string, required: true
  attr :role, :string, required: true
  slot :inner_block, required: true

  defp attention(assigns) do
    ~H"""
    <.link
      navigate={@navigate}
      class="relative z-10 inline-flex items-center gap-1 text-foreground hover:underline"
      data-role={@role}
    >
      <.icon name={@icon} class={"size-3.5 #{@color}"} /> {render_slot(@inner_block)}
    </.link>
    """
  end

  defp inside(list, project), do: list.details.inside[project.id] || %{}

  defp summary(inside) do
    case for area <- Areas.project(), count = inside[area.key], do: Areas.count(area, count) do
      [] -> "Empty"
      counts -> counts |> Enum.take(3) |> Enum.join(", ")
    end
  end
end

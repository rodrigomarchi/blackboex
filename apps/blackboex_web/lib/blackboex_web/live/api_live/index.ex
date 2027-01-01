defmodule BlackboexWeb.ApiLive.Index do
  @moduledoc "The APIs of a project: how to call each one, what it gives, and its last calls."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :apis}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.ApiLive.Edit.Helpers, only: [edit_tab_path: 3]
  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_latency: 1]
  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.Components.UI.StatusDot

  alias Blackboex.Apis
  alias Blackboex.Apis.DashboardQueries

  @days 14
  @working ~w(pending generating validating)

  @impl BlackboexWeb.Hooks.ThingList
  def list(:apis, scope), do: Apis.list_for_project(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(apis, _scope), do: DashboardQueries.api_use(apis, @days)

  @impl BlackboexWeb.Hooks.ThingList
  def filters do
    [
      %{key: "published", label: "Published", match: &(&1.status == "published")},
      %{key: "not-published", label: "Not published", match: &(&1.status != "published")}
    ]
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={api}>
        <.thing_card list={@list} thing={api}>
          <:preview>
            <.api_picture
              method={api.method}
              path={address(@current_scope, api)}
              response={api.example_response}
            />
          </:preview>
          <:subtitle>{api.description}</:subtitle>
          <:status><.api_status api={api} /></:status>
          <:menu>
            <.menu_item icon="hero-play-mini" navigate={edit_tab_path(@current_scope, api, "run")}>
              Try it
            </.menu_item>
            <.menu_item
              icon="hero-chart-bar-mini"
              navigate={edit_tab_path(@current_scope, api, "metrics")}
            >
              Metrics
            </.menu_item>
          </:menu>
          <.link
            navigate={edit_tab_path(@current_scope, api, "metrics")}
            class="relative z-10 -m-1 mt-auto flex items-end justify-between gap-3 rounded-lg p-1 hover:bg-muted/40"
          >
            <span>
              <span class="text-lg font-semibold leading-none tabular-nums" data-role="total">
                {@list.details[api.id].total}
              </span>
              <span class="text-xs text-muted-foreground">
                {if @list.details[api.id].total == 1, do: "call", else: "calls"} in 14 days
              </span>
              <span :if={@list.details[api.id].total > 0} class="mt-1 flex gap-3 text-xs">
                <span class="text-muted-foreground">
                  {format_latency(@list.details[api.id].latency)}
                </span>
                <span
                  :if={@list.details[api.id].errors > 0}
                  class="text-destructive"
                  data-role="errors"
                >
                  {errors(@list.details[api.id].errors)}
                </span>
              </span>
            </span>
            <.mini_bars
              values={@list.details[api.id].days}
              label="Calls in each of the last 14 days"
              class="text-accent-blue"
            />
          </.link>
          <:footer>
            <span class="inline-flex items-center gap-1">
              <.icon
                name={if api.requires_auth, do: "hero-key-mini", else: "hero-globe-alt-mini"}
                class="size-3.5"
              />
              {if api.requires_auth, do: "Needs a key", else: "Anyone with the address"}
            </span>
            <span class="relative z-10 ml-auto -my-1.5">
              <.copy_button
                :if={api.status == "published"}
                url={BlackboexWeb.Endpoint.url() <> address(@current_scope, api)}
              />
            </span>
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end

  attr :api, :map, required: true

  defp api_status(assigns) do
    {status, label} =
      case assigns.api do
        %{generation_status: working} when working in @working -> {"running", "AI is working"}
        %{status: "published"} -> {"active", "Published"}
        _not_yet -> {"draft", "Not published"}
      end

    assigns = assign(assigns, status: status, label: label)

    ~H"""
    <.status_dot status={@status} label={@label} pulse={@status == "running"} />
    """
  end

  defp address(scope, api), do: api_path(scope.organization, scope.project, api)

  defp errors(1), do: "1 error"
  defp errors(count), do: "#{count} errors"
end

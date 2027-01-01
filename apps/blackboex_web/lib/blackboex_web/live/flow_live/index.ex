defmodule BlackboexWeb.FlowLive.Index do
  @moduledoc "The flows of a project: a drawing of the steps, if it is active and its last runs."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :flows}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.DropdownMenu, only: [menu_item: 1]
  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.StatusStrip
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.StatusDot

  alias Blackboex.FlowExecutions
  alias Blackboex.Flows

  @last_runs 14

  @impl BlackboexWeb.Hooks.ThingList
  def list(:flows, scope), do: Flows.list_for_project(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(flows, _scope),
    do: %{runs: FlowExecutions.last_runs(flows, @last_runs), now: DateTime.utc_now()}

  @impl BlackboexWeb.Hooks.ThingList
  def filters do
    [
      %{key: "active", label: "Active", match: &(&1.status == "active")},
      %{key: "not-active", label: "Not active", match: &(&1.status != "active")}
    ]
  end

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={flow}>
        <.thing_card list={@list} thing={flow}>
          <:preview><.flow_picture definition={flow.definition} /></:preview>
          <:subtitle>{flow.description}</:subtitle>
          <:status>
            <.status_dot
              status={flow.status}
              label={if flow.status == "active", do: "Active", else: "Draft"}
            />
          </:status>
          <:menu>
            <.menu_item
              icon="hero-document-duplicate-mini"
              navigate={"#{@list.base}/#{flow.id}/copy"}
            >
              Copy
            </.menu_item>
            <.menu_item icon="hero-beaker-mini" navigate={"#{@list.base}/#{flow.id}/quality"}>
              Quality tests
            </.menu_item>
          </:menu>
          <:footer>
            <span class="relative z-10">
              <.status_strip items={runs(@list, flow)} size={14} />
            </span>
            <span class="ml-auto" data-role="last-run">{last_run(@list, flow)}</span>
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end

  defp runs(list, flow) do
    for run <- list.details.runs[flow.id] || [] do
      %{
        status: run.status,
        title: "#{said(run.status)}, #{since(run.inserted_at, list.details.now)}",
        path: "#{list.base}/#{flow.id}/edit?execution=#{run.id}"
      }
    end
  end

  defp last_run(list, flow) do
    case List.last(list.details.runs[flow.id] || []) do
      nil -> "Never ran"
      %{status: "failed"} = run -> "Failed #{since(run.inserted_at, list.details.now)}"
      run -> "Ran #{since(run.inserted_at, list.details.now)}"
    end
  end

  defp said("completed"), do: "Worked"
  defp said("failed"), do: "Failed"
  defp said("halted"), do: "Waiting"
  defp said("cancelled"), do: "Cancelled"
  defp said(_running), do: "Running"
end

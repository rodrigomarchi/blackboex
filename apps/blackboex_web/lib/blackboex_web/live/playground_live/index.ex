defmodule BlackboexWeb.PlaygroundLive.Index do
  @moduledoc "The playgrounds of a project: the first lines of the code, and how the last run went."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ThingList, :playgrounds}
  @behaviour BlackboexWeb.Hooks.ThingList

  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.ThingCard
  import BlackboexWeb.Components.Shared.ThingList
  import BlackboexWeb.Components.StatusHelpers, only: [execution_status_dot: 1]
  import BlackboexWeb.Components.TimeFormat

  alias Blackboex.Playgrounds

  @impl BlackboexWeb.Hooks.ThingList
  def list(:playgrounds, scope), do: Playgrounds.list_for_project(scope.project.id)

  @impl BlackboexWeb.Hooks.ThingList
  def details(playgrounds, _scope),
    do: %{runs: Playgrounds.last_runs(playgrounds), now: DateTime.utc_now()}

  @impl Phoenix.LiveView
  def render(assigns) do
    ~H"""
    <.thing_list list={@list}>
      <:card :let={playground}>
        <.thing_card list={@list} thing={playground}>
          <:preview><.code_picture code={playground.code} /></:preview>
          <:subtitle>{playground.description}</:subtitle>
          <:footer>
            <.last_run run={@list.details.runs[playground.id]} now={@list.details.now} />
            <span class="ml-auto tabular-nums">{lines(playground.code)}</span>
          </:footer>
        </.thing_card>
      </:card>
    </.thing_list>
    """
  end

  attr :run, :map, required: true
  attr :now, :any, required: true

  defp last_run(%{run: nil} = assigns), do: ~H|<span data-role="last-run">Never ran</span>|

  defp last_run(assigns) do
    ~H"""
    <span class="inline-flex items-center gap-1.5" data-role="last-run">
      <span class={["size-1.5 rounded-full", execution_status_dot(@run.status)]} />
      {if @run.status == "error", do: "Failed", else: "Ran"} {since(@run.inserted_at, @now)}
    </span>
    """
  end

  defp lines(code) do
    case length(String.split(String.trim(code || ""), "\n", trim: true)) do
      1 -> "1 line"
      count -> "#{count} lines"
    end
  end
end

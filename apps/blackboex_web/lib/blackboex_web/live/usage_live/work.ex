defmodule BlackboexWeb.UsageLive.Work do
  @moduledoc "How much the flows or the APIs work: the totals, when it was and which ones did it."

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.Breakdown
  import BlackboexWeb.Components.Shared.Charts

  import BlackboexWeb.Components.Shared.DashboardHelpers,
    only: [format_duration: 1, format_number: 1]

  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.StatCard
  import BlackboexWeb.Components.TimeFormat, only: [clock: 1]

  alias Blackboex.FlowSchedules
  alias BlackboexWeb.Areas

  @words %{
    flows: %{one: "run", many: "runs", total: "Runs"},
    apis: %{one: "call", many: "calls", total: "Calls"}
  }

  attr :kind, :atom, required: true, values: [:flows, :apis]
  attr :report, :map, required: true, doc: "from `Blackboex.Usage`"
  attr :period, :atom, required: true, values: [:day, :week, :month]
  attr :timezone, :string, required: true
  attr :projects, :map, required: true, doc: "the projects of the report, by id"
  attr :project, :map, default: nil, doc: "when the numbers are of one project"
  attr :org_path, :string, required: true

  @spec work(map()) :: Phoenix.LiveView.Rendered.t()
  def work(%{report: %{total: 0}} = assigns) do
    assigns = assign(assigns, area: Areas.get(assigns.kind), word: @words[assigns.kind].one)

    ~H"""
    <.empty_state
      icon={@area.icon}
      icon_class={"text-#{@area.color}"}
      title={"No #{@word} in this time"}
      description={"Choose a longer time, or come back when your #{Areas.many(@area)} have worked."}
    />
    """
  end

  def work(assigns) do
    %{kind: kind, report: report} = assigns
    labels = labels(report.moments, assigns.period, assigns.timezone)

    assigns =
      assign(assigns,
        area: Areas.get(kind),
        words: @words[kind],
        all: chart(report.moments, labels, & &1.total),
        failed: chart(report.moments, labels, & &1.failed),
        rows: Enum.map(report.top, &row(&1, assigns))
      )

    ~H"""
    <.stat_grid cols="4">
      <.stat_card
        label={@words.total}
        value={format_number(@report.total)}
        icon={@area.icon}
        icon_class={"text-#{@area.color}"}
      />
      <.stat_card
        label="Failed"
        value={"#{format_number(@report.failed)} (#{percent(@report.failed, @report.total)})"}
        color={if @report.failed > 0, do: "destructive"}
        icon="hero-exclamation-triangle"
        icon_class="text-destructive"
      />
      <.stat_card
        label="On average"
        value={duration(@report.average_ms)}
        icon="hero-clock"
        icon_class="text-accent-amber"
      />
      <.stat_card
        label="95% take up to"
        value={duration(@report.slow_ms)}
        icon="hero-arrow-trending-up"
        icon_class="text-accent-sky"
      />
    </.stat_grid>

    <p :if={@report.waited > 0} class="text-muted-caption" data-role="waited">
      {waited(@report.waited)}
    </p>

    <div class="grid gap-4 lg:grid-cols-2">
      <.panel class="p-6">
        <.bar_chart
          title={"All the #{@words.many}"}
          data={@all}
          format={&format_number/1}
          class="h-52"
        />
      </.panel>
      <.panel class="p-6">
        <.bar_chart
          title="The ones that failed"
          data={@failed}
          format={&format_number/1}
          color="var(--color-chart-2)"
          class="h-52"
        />
      </.panel>
    </div>

    <.breakdown
      id="usage-top"
      title="The ones that worked the most"
      icon={@area.icon}
      icon_class={"text-#{@area.color}"}
      rows={@rows}
      empty="Nothing yet."
    />
    """
  end

  defp chart(moments, labels, value),
    do: Enum.zip_with(moments, labels, &%{label: &2, value: value.(&1)})

  # The hours are of who looks. The days follow the UTC time, as the counts do
  defp labels(moments, :day, timezone),
    do: moments |> Enum.map(& &1.at) |> FlowSchedules.to_local(timezone) |> Enum.map(&clock/1)

  defp labels(moments, _days, _timezone),
    do: Enum.map(moments, &Calendar.strftime(&1.at, "%b %-d"))

  defp row(part, %{kind: kind, project: only} = assigns) do
    project = assigns.projects[part.project_id]
    area = Areas.get(kind)

    detail =
      [
        if(part.failed == 0,
          do: "none failed",
          else: "#{format_number(part.failed)} failed (#{percent(part.failed, part.total)})"
        ),
        if(part.average_ms, do: "#{duration(part.average_ms)} on average"),
        if(only == nil, do: project.name)
      ]

    %{
      key: part.id,
      name: part.name,
      icon: area.icon,
      color: area.color,
      amount: part.total,
      value: count(part.total, @words[kind]),
      detail: detail |> Enum.reject(&is_nil/1) |> Enum.join(" · "),
      path: "#{assigns.org_path}/projects/#{project.slug}#{area.path}/#{page(kind, part)}"
    }
  end

  defp page(:flows, flow), do: "#{flow.id}/edit"
  defp page(:apis, api), do: "#{api.slug}/edit/metrics"

  defp waited(1), do: "1 run waited for a person or an event. The times do not include it."

  defp waited(runs) do
    "#{format_number(runs)} runs waited for a person or an event. The times do not include them."
  end

  defp count(1, words), do: "1 #{words.one}"
  defp count(count, words), do: "#{format_number(count)} #{words.many}"

  defp duration(nil), do: "—"
  defp duration(ms), do: format_duration(round(ms))

  defp percent(0, _total), do: "0%"

  defp percent(part, total) do
    case round(part / total * 100) do
      0 -> "less than 1%"
      share -> "#{share}%"
    end
  end
end

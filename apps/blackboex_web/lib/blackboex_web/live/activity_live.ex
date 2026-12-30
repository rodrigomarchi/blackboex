defmodule BlackboexWeb.ActivityLive do
  @moduledoc "Who did what in the organization, and when. Only for its owners and admins."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.ActivityFeed
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.FilterTabs
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.TimeFormat, only: [clock: 1, day: 2]
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.OrgSettingsLive, only: [org_settings_tabs: 1]

  alias Blackboex.Audit
  alias Blackboex.FlowSchedules
  alias Blackboex.Policy
  alias BlackboexWeb.ActivityFilters

  @looks %{
    all: {"All", "hero-queue-list-mini", "text-primary"},
    login: {"Logins", "hero-arrow-right-end-on-rectangle-mini", "text-accent-sky"},
    people: {"People", "hero-user-group-mini", "text-accent-blue"},
    secrets: {"Secrets", "hero-key-mini", "text-accent-amber"},
    open: {"Open to others", "hero-globe-alt-mini", "text-accent-emerald"},
    decisions: {"Decisions", "hero-hand-raised-mini", "text-accent-violet"},
    settings: {"Settings", "hero-cog-6-tooth-mini", "text-accent-teal"},
    gone: {"Deleted, moved", "hero-trash-mini", "text-accent-red"}
  }

  @impl true
  def mount(_params, _session, socket) do
    %{organization: organization} = scope = socket.assigns.current_scope

    if Policy.authorize?(:organization_audit, scope, organization) do
      people = for user <- Audit.people(organization.id), do: {user.email, user.id}

      {:ok,
       assign(socket,
         page_title: "Activity",
         base: org_path(scope, "/activity"),
         timezone: BlackboexWeb.ViewerTimezone.get(socket),
         people: [{"Everyone", ""}] ++ people ++ [{"The server", "server"}]
       )}
    else
      {:ok,
       socket
       |> put_flash(:error, "Only owners and admins see the activity.")
       |> push_navigate(to: org_path(scope))}
    end
  end

  @impl true
  def handle_params(params, _url, socket) do
    view = ActivityFilters.read(params)
    organization = socket.assigns.current_scope.organization
    filters = ActivityFilters.to_audit(view)
    counts = Audit.counts(organization.id, filters)

    {:noreply,
     assign(socket,
       view: view,
       counts: counts,
       pages: max(ceil(counts[view.group || :all] / Audit.page_size()), 1),
       days: organization.id |> Audit.list(filters, view.page) |> by_day(socket.assigns.timezone)
     )}
  end

  @impl true
  def handle_event("filter", params, socket) do
    changes = params |> ActivityFilters.read() |> Map.take([:user_id, :days])

    path =
      ActivityFilters.path(
        socket.assigns.base,
        socket.assigns.view,
        [page: 1] ++ Keyword.new(changes)
      )

    {:noreply, push_patch(socket, to: path)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-queue-list" icon_class="text-accent-blue" title="Activity">
      <:actions>
        <.button
          :if={@counts.all > 0}
          variant="outline"
          href={ActivityFilters.path("#{@base}/export", @view)}
          download
        >
          <.icon name="hero-arrow-down-tray" class="mr-2 size-4 text-accent-sky" /> Export CSV
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.org_settings_tabs current_scope={@current_scope} active="activity" />

      <div class="max-w-4xl space-y-5">
        <form id="activity-filters" phx-change="filter" class="grid gap-3 sm:grid-cols-[1fr_12rem]">
          <.inline_select
            name="person"
            options={@people}
            value={@view.user_id}
            aria-label="Person"
          />
          <.inline_select
            name="days"
            options={ActivityFilters.periods()}
            value={@view.days || "all"}
            aria-label="Period"
          />
        </form>

        <.filter_tabs
          filters={tabs(@view, @counts, @base)}
          active={@view.group || :all}
          label="Kind of activity"
        />

        <.activity_feed :if={@days != []} days={@days} />
        <.empty_state
          :if={@days == []}
          icon="hero-queue-list"
          icon_class="text-accent-blue"
          title="Nothing here"
          description="Logins, people, keys, settings, what is open to others and what is deleted appear here. Choose another period or another person."
        />

        <.pager
          page={@view.page}
          pages={@pages}
          path={&ActivityFilters.path(@base, @view, page: &1)}
        />

        <.hint icon="hero-clock-mini">
          {kept(@current_scope.organization.activity_days)}
          <.link
            navigate={org_path(@current_scope, "/settings/general")}
            class="font-medium text-foreground underline underline-offset-2"
          >Change it</.link>
        </.hint>
      </div>
    </.page>
    """
  end

  defp kept(nil), do: "The activity stays forever."
  defp kept(365), do: "The activity stays for 1 year."
  defp kept(days), do: "The activity stays for #{days} days."

  # ── Data ─────────────────────────────────────────────────────

  defp tabs(view, counts, base) do
    for group <- [:all | Audit.groups()] do
      {label, icon, icon_class} = @looks[group]

      %{
        key: group,
        label: label,
        icon: icon,
        icon_class: icon_class,
        count: counts[group],
        path: ActivityFilters.path(base, view, group: if(group != :all, do: group), page: 1)
      }
    end
  end

  defp by_day(logs, timezone) do
    [now | locals] =
      FlowSchedules.to_local([DateTime.utc_now() | Enum.map(logs, & &1.inserted_at)], timezone)

    today = NaiveDateTime.to_date(now)

    logs
    |> Enum.zip(locals)
    |> Enum.chunk_by(fn {_log, local} -> NaiveDateTime.to_date(local) end)
    |> Enum.map(fn [{_log, local} | _others] = entries ->
      {local |> NaiveDateTime.to_date() |> day(today), Enum.map(entries, &entry/1)}
    end)
  end

  defp entry({log, local}) do
    {_label, icon, "text-" <> color} = @looks[Audit.group(log.action)]

    %{
      id: log.id,
      icon: icon,
      color: color,
      who: Audit.person(log),
      words: Audit.words(log.action),
      name: log.name,
      detail: log.detail,
      place: place(log),
      time: clock(local),
      title: title(log)
    }
  end

  defp place(%{action: "project." <> _change}), do: nil
  defp place(%{project_id: nil}), do: nil
  defp place(%{project: nil}), do: "A project that is gone"
  defp place(%{project: project}), do: project.name

  defp title(%{ip_address: nil} = log), do: utc(log)
  defp title(%{ip_address: ip} = log), do: "#{utc(log)} from #{ip}"

  defp utc(log), do: Calendar.strftime(log.inserted_at, "%Y-%m-%d %H:%M:%S UTC")
end

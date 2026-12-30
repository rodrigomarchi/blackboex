defmodule BlackboexWeb.Components.FlowEditor.VersionsDrawer do
  @moduledoc """
  The history of a flow: every version, who made it and what it changed. A person compares two
  versions and goes back to an earlier one.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.FlowEditor.FlowChanges
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.InlineSelect

  @origins %{
    "created" => %{label: "First version", icon: "hero-flag", color: "accent-emerald"},
    "edited" => %{label: "Edited", icon: "hero-pencil-square", color: "accent-sky"},
    "ai" => %{label: "Changed by the AI", icon: "hero-sparkles", color: "accent-violet"},
    "restored" => %{label: "Went back", icon: "hero-arrow-uturn-left", color: "accent-amber"},
    "copied" => %{label: "Sent here", icon: "hero-paper-airplane", color: "accent-blue"},
    "sample" => %{label: "Sample updated", icon: "hero-gift", color: "accent-teal"}
  }

  attr :versions, :list,
    required: true,
    doc: "`nil` when the drawer is closed. The last one first"

  attr :selected, :map, required: true, doc: "`%{version, base, changes}` from `FlowLive.Debug`"
  attr :expanded, :boolean, default: false

  @spec versions_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def versions_drawer(%{versions: nil} = assigns), do: ~H""

  def versions_drawer(assigns) do
    ~H"""
    <.drawer
      title={if @selected, do: "Version #{@selected.version.number}", else: "Versions"}
      icon="hero-square-3-stack-3d"
      icon_class="bg-accent-amber/10 text-accent-amber"
      on_back={@selected && "deselect_version"}
      on_expand="toggle_debug_expand"
      expanded={@expanded}
      on_close="close_versions"
      body_class={nil}
      data-testid="flow-versions-drawer"
    >
      <:note :if={!@selected}>
        <span class="text-xs tabular-nums text-muted-foreground">{length(@versions)}</span>
      </:note>
      <%= cond do %>
        <% @versions == [] -> %>
          <.empty_state
            icon="hero-square-3-stack-3d"
            title="No versions yet"
            description="Each time you save a change, it becomes a version here. You can compare them and go back."
            class="m-4 p-8"
          />
        <% @selected -> %>
          <.comparison selected={@selected} versions={@versions} />
        <% true -> %>
          <.timeline versions={@versions} />
      <% end %>
    </.drawer>
    """
  end

  attr :versions, :list, required: true

  defp timeline(assigns) do
    assigns = assign(assigns, now: DateTime.utc_now(), current: hd(assigns.versions).number)

    ~H"""
    <ol class="relative py-2 before:absolute before:bottom-8 before:left-8 before:top-8 before:w-px before:bg-border">
      <li :for={version <- @versions}>
        <button
          type="button"
          class="relative flex w-full items-start gap-3 px-4 py-3 text-left transition-colors hover:bg-muted/30"
          phx-click="select_version"
          phx-value-number={version.number}
          data-role="version"
          data-number={version.number}
          data-origin={version.origin}
        >
          <span class="rounded-lg bg-card">
            <.icon_badge icon={look(version).icon} color={look(version).color} />
          </span>
          <span class="min-w-0 flex-1">
            <span class="flex items-center gap-2">
              <span class="text-sm font-semibold tabular-nums">Version {version.number}</span>
              <.badge
                :if={version.number == @current}
                variant="status"
                size="xs"
                class="bg-status-completed/15 text-status-completed-foreground"
              >
                now
              </.badge>
            </span>
            <span class="line-clamp-2 text-xs">{version.summary || look(version).label}</span>
            <span class="mt-0.5 block truncate text-2xs text-muted-foreground">
              {since(version.inserted_at, @now)}{author(version)}
            </span>
          </span>
          <.icon
            name="hero-chevron-right-mini"
            class="mt-2 size-3.5 shrink-0 text-muted-foreground/40"
          />
        </button>
      </li>
    </ol>
    """
  end

  attr :selected, :map, required: true
  attr :versions, :list, required: true

  defp comparison(assigns) do
    version = assigns.selected.version

    assigns =
      assign(assigns,
        version: version,
        current?: version.number == hd(assigns.versions).number,
        others: Enum.reject(assigns.versions, &(&1.number == version.number))
      )

    ~H"""
    <div class="space-y-5 p-4" data-role="version-comparison">
      <div class="flex items-start gap-3">
        <.icon_badge icon={look(@version).icon} color={look(@version).color} />
        <div class="min-w-0 flex-1">
          <p class="break-words text-sm font-medium">{@version.summary || look(@version).label}</p>
          <p class="text-2xs text-muted-foreground">
            {since(@version.inserted_at, DateTime.utc_now())}{author(@version)}
          </p>
        </div>
      </div>

      <div :if={!@current?} class="space-y-2">
        <.button
          variant="primary"
          size="sm"
          class="w-full"
          phx-click="restore_version"
          phx-value-number={@version.number}
          data-testid="flow-version-restore"
        >
          <.icon name="hero-arrow-uturn-left" class="mr-1.5 size-4" /> Go back to this version
        </.button>
        <.hint>It becomes a new version. The others stay here.</.hint>
      </div>

      <div class="space-y-3">
        <form
          :if={@others != []}
          id="version-compare"
          phx-change="compare_version"
          class="flex items-center gap-2"
        >
          <span class="shrink-0 text-xs text-muted-foreground">What changes from</span>
          <.inline_select
            name="base"
            value={@selected.base || ""}
            options={
              if(@selected.base, do: [], else: [{"an empty flow", ""}]) ++
                Enum.map(@others, &{"version #{&1.number}", &1.number})
            }
            class="py-1.5"
            aria-label="Version to compare with"
          />
        </form>
        <.changes_summary changes={@selected.changes} />
        <.flow_changes id="version-changes" changes={@selected.changes} />
      </div>
    </div>
    """
  end

  defp look(version), do: @origins[version.origin]

  defp author(%{created_by: %{email: email}}), do: " · #{email}"
  defp author(_version), do: nil
end

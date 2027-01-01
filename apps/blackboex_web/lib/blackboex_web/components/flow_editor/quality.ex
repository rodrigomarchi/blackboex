defmodule BlackboexWeb.Components.FlowEditor.Quality do
  @moduledoc """
  How good the answers of a flow are: the score of a run, how it was before, each case with what its
  checks found, and the fields to write a check.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1]
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.InlineTextarea

  @kinds [
    {"has", "has", "hero-magnifying-glass", "accent-sky"},
    {"has_not", "does not have", "hero-no-symbol", "accent-rose"},
    {"equals", "is exactly", "hero-equals", "accent-blue"},
    {"at_least", "is at least", "hero-arrow-trending-up", "accent-amber"},
    {"at_most", "is at most", "hero-arrow-trending-down", "accent-orange"},
    {"ran", "goes through", "hero-map-pin", "accent-emerald"},
    {"not_ran", "does not go through", "hero-minus-circle", "accent-red"},
    {"ai", "an AI confirms", "hero-sparkles", "accent-violet"}
  ]
  @looks Map.new(@kinds, fn {kind, label, icon, color} -> {kind, {label, icon, color}} end)

  @statuses %{
    waiting: {"Running", "hero-arrow-path", "text-accent-blue"},
    passed: {"Good", "hero-check-circle", "text-success"},
    failed: {"Not good", "hero-x-circle", "text-destructive"},
    error: {"No answer to check", "hero-exclamation-triangle", "text-warning"},
    nothing: {"Not tried yet", "hero-minus-circle", "text-muted-foreground/50"}
  }

  @changes %{
    better: {"Better", "hero-arrow-up-micro", "bg-success/15 text-success-foreground"},
    worse: {"Worse", "hero-arrow-down-micro", "bg-destructive/15 text-destructive"},
    new: {"New", "hero-plus-micro", "bg-accent-sky/15 text-accent-sky"}
  }

  # ── Score ────────────────────────────────────────────────────

  attr :run, :map, required: true
  attr :runs, :list, required: true, doc: "the last ones, the newest first"
  attr :changes, :map, default: %{}, doc: "from `Quality.changes/2`"
  attr :path, :string, required: true, doc: "of the page, which gets `run`"

  @spec quality_score(map()) :: Phoenix.LiveView.Rendered.t()
  def quality_score(assigns) do
    changes = assigns.changes |> Map.values() |> Enum.frequencies()
    waiting = Enum.count(assigns.run.results, &(&1.status == :waiting))

    assigns =
      assign(assigns,
        better: changes[:better],
        worse: changes[:worse],
        waiting: waiting,
        runs: Enum.reverse(assigns.runs)
      )

    ~H"""
    <.panel
      class={["grid gap-6 p-5", length(@runs) > 1 && "sm:grid-cols-[1fr_auto]"]}
      data-role="quality-score"
    >
      <div class="space-y-3">
        <div class="flex items-end gap-3">
          <p class="text-4xl font-semibold tabular-nums leading-none">
            {@run.passed}<span class="text-lg text-muted-foreground">/{@run.total}</span>
          </p>
          <p class="pb-0.5 text-sm text-muted-foreground">
            {if @run.status == :running,
              do: "good so far, #{@waiting} still running",
              else: "good answers"}
          </p>
        </div>
        <div class="flex h-2 gap-0.5" aria-hidden="true">
          <span
            :for={result <- sorted(@run.results)}
            class={["flex-1 rounded-full", bar(result.status)]}
          />
        </div>
        <div class="flex flex-wrap items-center gap-x-4 gap-y-2 text-xs text-muted-foreground">
          <span class="inline-flex items-center gap-1" data-role="run-version">
            <.icon name="hero-square-3-stack-3d-micro" class="size-3.5 text-accent-amber" />
            Version {@run.version}
          </span>
          <span class="inline-flex items-center gap-1">
            <.icon name="hero-clock-micro" class="size-3.5 text-accent-sky" />
            <.local_time id={"quality-run-#{@run.id}-at"} at={@run.inserted_at} />
          </span>
          <span
            :if={@run.cost_micros > 0}
            class="inline-flex items-center gap-1"
            title="What the AI cost in this run"
          >
            <.icon name="hero-currency-dollar-micro" class="size-3.5 text-accent-emerald" />
            {format_cost(@run.cost_micros)}
          </span>
          <span :if={@better} class="inline-flex items-center gap-1 text-success-foreground">
            <.icon name="hero-arrow-up-micro" class="size-3.5" /> {@better} better
          </span>
          <span :if={@worse} class="inline-flex items-center gap-1 text-destructive">
            <.icon name="hero-arrow-down-micro" class="size-3.5" /> {@worse} worse
          </span>
        </div>
      </div>

      <nav :if={length(@runs) > 1} aria-label="Runs" class="space-y-1.5">
        <div class="flex h-16 items-end gap-1">
          <.link
            :for={run <- @runs}
            patch={"#{@path}?run=#{run.id}"}
            title={"Version #{run.version}: #{run.passed} of #{run.total}"}
            aria-current={run.id == @run.id && "true"}
            data-role="quality-run"
            class={[
              "flex h-full w-3 items-end overflow-hidden rounded-sm bg-muted/60 hover:bg-muted",
              run.id == @run.id && "ring-2 ring-primary ring-offset-2 ring-offset-card"
            ]}
          >
            <span class="w-full bg-success" style={"height: #{percent(run)}%"} />
          </.link>
        </div>
        <p class="text-right text-2xs text-muted-foreground">Last {length(@runs)} runs</p>
      </nav>
    </.panel>
    """
  end

  defp sorted(results),
    do:
      Enum.sort_by(
        results,
        &Enum.find_index([:passed, :failed, :error, :waiting], fn s -> s == &1.status end)
      )

  defp bar(:passed), do: "bg-success"
  defp bar(:failed), do: "bg-destructive"
  defp bar(:error), do: "bg-warning"
  defp bar(:waiting), do: "bg-muted animate-pulse"

  defp percent(%{total: 0}), do: 0
  defp percent(run), do: round(run.passed * 100 / run.total)

  # ── Cases ────────────────────────────────────────────────────

  attr :status, :atom, required: true, doc: "of a result, or `:nothing`"
  attr :class, :any, default: nil

  @spec quality_status(map()) :: Phoenix.LiveView.Rendered.t()
  def quality_status(assigns) do
    {label, icon, color} = @statuses[assigns.status]
    assigns = assign(assigns, label: label, icon: icon, color: color)

    ~H"""
    <span title={@label} class={["inline-flex shrink-0", @class]} data-status={@status}>
      <.icon name={@icon} class={["size-5", @color, @status == :waiting && "animate-spin"]} />
      <span class="sr-only">{@label}</span>
    </span>
    """
  end

  attr :change, :atom, required: true, doc: "`:better`, `:worse`, `:new`, `:same` or `nil`"

  @spec quality_change(map()) :: Phoenix.LiveView.Rendered.t()
  def quality_change(%{change: change} = assigns) when is_map_key(@changes, change) do
    {label, icon, class} = @changes[change]
    assigns = assign(assigns, label: label, icon: icon, class: class)

    ~H"""
    <.badge variant="status" size="xs" class={"gap-0.5 #{@class}"} data-change={@change}>
      <.icon name={@icon} class="size-3" /> {@label}
    </.badge>
    """
  end

  def quality_change(assigns), do: ~H""

  attr :kinds, :list, required: true

  @spec check_icons(map()) :: Phoenix.LiveView.Rendered.t()
  def check_icons(assigns) do
    assigns = assign(assigns, :looks, @looks)

    ~H"""
    <span class="flex items-center gap-1">
      <span :for={kind <- @kinds} title={elem(@looks[kind], 0)}>
        <.icon
          name={elem(@looks[kind], 1)}
          class={["size-3.5", "text-" <> elem(@looks[kind], 2)]}
        />
      </span>
    </span>
    """
  end

  attr :checks, :list, required: true
  attr :names, :map, required: true, doc: "of the steps and tools, by key"

  @doc "What each check wants, and what it found when it was tried."
  @spec check_list(map()) :: Phoenix.LiveView.Rendered.t()
  def check_list(assigns) do
    assigns = assign(assigns, :looks, @looks)

    ~H"""
    <ul class="divide-y rounded-lg border bg-card">
      <li
        :for={check <- @checks}
        class="flex items-start gap-3 px-3 py-2.5"
        data-role="check"
        data-passed={to_string(check.passed)}
      >
        <% {label, icon, color} = @looks[check.kind] %>
        <.icon_badge icon={icon} color={color} />
        <div class="min-w-0 flex-1 space-y-0.5">
          <p class="break-words text-sm">
            <span class="text-muted-foreground">{wants(check, label)}</span>
            <span class="font-medium">{value(check, @names)}</span>
          </p>
          <p :if={check.reason} class="break-words text-xs text-muted-foreground">{check.reason}</p>
        </div>
        <.icon
          :if={check.passed != nil}
          name={if check.passed, do: "hero-check", else: "hero-x-mark"}
          class={["mt-1.5 size-4", if(check.passed, do: "text-success", else: "text-destructive")]}
        />
      </li>
    </ul>
    """
  end

  defp wants(%{kind: kind}, label) when kind in ~w(ran not_ran), do: "It #{label}"
  defp wants(%{kind: "ai", field: field}, _label) when field in [nil, ""], do: "An AI confirms:"
  defp wants(%{kind: "ai", field: field}, _label), do: "An AI confirms in #{field}:"
  defp wants(%{field: field}, label) when field in [nil, ""], do: "The answer #{label}"
  defp wants(%{field: field}, label), do: "#{field} #{label}"

  defp value(%{kind: kind, value: key}, names) when kind in ~w(ran not_ran),
    do: Map.get(names, key, key)

  defp value(%{value: value}, _names), do: value

  # ── Write a check ────────────────────────────────────────────

  @tiles [
    {"has", "Has a text", "hero-magnifying-glass", "accent-sky"},
    {"at_least", "Has a number", "hero-calculator", "accent-amber"},
    {"ran", "Goes through a step", "hero-map-pin", "accent-emerald"},
    {"ai", "An AI confirms", "hero-sparkles", "accent-violet"}
  ]

  @doc "Buttons that add a check. Sends `add_check` with `kind`."
  @spec add_check(map()) :: Phoenix.LiveView.Rendered.t()
  def add_check(assigns) do
    assigns = assign(assigns, :tiles, @tiles)

    ~H"""
    <div class="grid grid-cols-2 gap-2 sm:grid-cols-4">
      <button
        :for={{kind, label, icon, color} <- @tiles}
        type="button"
        phx-click="add_check"
        phx-value-kind={kind}
        class="flex flex-col items-center gap-2 rounded-lg border border-dashed p-3 text-xs font-medium text-muted-foreground transition-colors hover:border-primary hover:text-foreground"
      >
        <.icon_badge icon={icon} color={color} /> {label}
      </button>
    </div>
    """
  end

  attr :index, :integer, required: true
  attr :check, :map, required: true, doc: "`kind`, `field` and `value`, as text"
  attr :steps, :list, required: true, doc: "`{name, key}` of what a flow can go through"
  attr :error, :string, default: nil

  @spec check_fields(map()) :: Phoenix.LiveView.Rendered.t()
  def check_fields(assigns) do
    {_label, icon, color} = @looks[assigns.check["kind"]]

    assigns =
      assign(assigns,
        icon: icon,
        color: color,
        name: "case[checks][#{assigns.index}]",
        kinds: Enum.map(@kinds, fn {kind, label, _icon, _color} -> {label, kind} end)
      )

    ~H"""
    <div class="flex items-start gap-3 px-4 py-3" data-role="check-fields">
      <.icon_badge icon={@icon} color={@color} class="mt-0.5" />
      <div class="min-w-0 flex-1 space-y-2">
        <div class="flex flex-wrap items-center gap-2">
          <.inline_input
            :if={@check["kind"] not in ~w(ran not_ran)}
            name={"#{@name}[field]"}
            value={@check["field"]}
            placeholder="The answer"
            aria-label="Field of the answer"
            title="A field of the answer, such as order.total. Empty means all of it"
            list="answer-fields"
            phx-debounce="300"
            class="w-40 text-sm"
          />
          <span :if={@check["kind"] in ~w(ran not_ran)} class="w-40 px-1 text-sm">The flow</span>
          <.inline_select
            name={"#{@name}[kind]"}
            value={@check["kind"]}
            options={@kinds}
            aria-label="What to check"
            class="w-44 text-sm"
          />
          <.inline_select
            :if={@check["kind"] in ~w(ran not_ran)}
            name={"#{@name}[value]"}
            value={@check["value"]}
            options={@steps}
            aria-label="Step"
            class="min-w-0 flex-1 text-sm"
          />
          <.inline_input
            :if={@check["kind"] not in ~w(ran not_ran ai)}
            name={"#{@name}[value]"}
            value={@check["value"]}
            placeholder={placeholder(@check["kind"])}
            aria-label="Value"
            phx-debounce="300"
            class="min-w-0 flex-1 text-sm"
          />
        </div>
        <.inline_textarea
          :if={@check["kind"] == "ai"}
          name={"#{@name}[value]"}
          value={@check["value"]}
          rows="2"
          placeholder="It says sorry for the delay, and does not promise a date"
          aria-label="What the AI must confirm"
          phx-debounce="300"
        />
        <p :if={@error} class="text-xs text-destructive">{@error}</p>
      </div>
      <.button
        type="button"
        variant="ghost-muted"
        size="icon-sm"
        phx-click="remove_check"
        phx-value-index={@index}
        title="Remove"
        aria-label={"Remove check #{@index + 1}"}
      >
        <.icon name="hero-x-mark" class="size-4" />
      </.button>
    </div>
    """
  end

  defp placeholder(kind) when kind in ~w(at_least at_most), do: "10"
  defp placeholder(_kind), do: "A word or a sentence"
end

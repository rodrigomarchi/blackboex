defmodule BlackboexWeb.DashboardLive.Spending do
  @moduledoc """
  What AI cost in a month: the total against the limit, each day, and where the money went. A
  project has its limits here, and the organization has the numbers of all its projects.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.Breakdown
  import BlackboexWeb.Components.Shared.Charts

  import BlackboexWeb.Components.Shared.DashboardHelpers,
    only: [format_cost: 1, format_number: 1, format_tokens: 1]

  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.MonthNav
  import BlackboexWeb.Components.Shared.StatCard
  import BlackboexWeb.Components.UI.InlineInput

  alias Blackboex.LLM

  # What each operation of `llm_usage` is for a person. Two of them can be the same thing
  @operations %{
    "api_agent" => {"AI of the APIs", "hero-cube", "accent-amber"},
    "doc_generator" => {"Documentation of the APIs", "hero-document-text", "accent-amber"},
    "test_generator" => {"Tests of the APIs", "hero-beaker", "accent-amber"},
    "flow_agent" => {"AI that builds flows", "hero-arrow-path", "accent-violet"},
    "page_agent" => {"AI of the pages", "hero-document", "accent-sky"},
    "playground_agent" => {"AI of the playgrounds", "hero-code-bracket", "accent-emerald"},
    "agent_planner" => {"Plans before a change", "hero-clipboard-document-check", "accent-blue"},
    "knowledge_index" => {"Reading documents", "hero-book-open", "accent-teal"},
    "knowledge_search" => {"Searches in documents", "hero-magnifying-glass", "accent-teal"},
    "llm_integration_test" => {"Tests of an integration", "hero-signal", "accent-cyan"},
    "flow_ai" => {"Flows that were deleted", "hero-trash", "accent-rose"}
  }

  attr :report, :map, required: true, doc: "from `Blackboex.LLM.spending_report/2`"
  attr :base_path, :string, required: true
  attr :org_path, :string, required: true
  attr :project, :map, default: nil, doc: "the only project of the report, with its limits"
  attr :can_limit?, :boolean, default: false, doc: "whether the person can change the limits"
  attr :editing, :map, default: nil, doc: "the limit that a person changes now"

  @spec spending(map()) :: Phoenix.LiveView.Rendered.t()
  def spending(assigns) do
    report = assigns.report
    projects = Map.new(report.projects, &{&1.id, &1})
    this_month? = report.month == Date.beginning_of_month(Date.utc_today())

    assigns =
      assign(assigns,
        this_month?: this_month?,
        status: this_month? && assigns.project && projects[assigns.project.id].status,
        projects: Enum.map(report.projects, &project_row(&1, assigns.org_path)),
        flows: Enum.map(report.flows, &flow_row(&1, projects, assigns)),
        interfaces: Enum.map(report.interfaces, &interface_row(&1, projects, assigns.org_path)),
        operations: Enum.map(report.operations, &operation_row/1),
        models: Enum.map(report.models, &model_row/1)
      )

    ~H"""
    <.month_nav month={@report.month} path={"#{@base_path}/settings/spending"} />

    <div class="grid gap-4 lg:grid-cols-[20rem_1fr]">
      <.panel padding="lg" class="flex flex-col p-6" data-role="spending-total">
        <p class="text-sm font-medium text-muted-foreground">Spent on AI</p>
        <p class="mt-1 text-4xl font-semibold tracking-tight">{format_cost(@report.total.cost)}</p>

        <div :if={@status} class="mt-5" data-role="spending-limit" data-level={@status.level}>
          <div class={["h-2 overflow-hidden rounded-full", track(@status.level)]}>
            <div
              class={["h-full rounded-full", fill(@status.level)]}
              style={"width: #{min(@status.percent, 100)}%"}
            />
          </div>
          <p class="mt-2 flex items-center gap-1.5 text-sm">
            <.icon name={level_icon(@status.level)} class={"size-4 #{level_text(@status.level)}"} />
            <span><b>{@status.percent}%</b> of {format_cost(@status.limit)}</span>
            <span class="text-muted-foreground">· {left(@status)}</span>
          </p>
        </div>

        <p :if={@project && @this_month? && !@status} class="mt-5 text-sm text-muted-foreground">
          Nothing stops the AI of this project. With a limit, it stops before the bill is a surprise.
        </p>

        <div class="flex-1" />
        <.button
          :if={@can_limit? && @this_month?}
          variant={if @status, do: "outline", else: "primary"}
          class="mt-5 w-full"
          phx-click="edit_limit"
          phx-value-scope="project"
          data-role="project-limit"
        >
          <.icon name="hero-shield-check" class="size-4" />
          {if @status, do: "Change the limit", else: "Set a monthly limit"}
        </.button>
      </.panel>

      <.panel class="p-6">
        <.bar_chart
          title="Each day"
          data={Enum.map(@report.days, &%{label: day(&1.day), value: &1.cost})}
          format={&format_cost/1}
          class="h-52"
        />
      </.panel>
    </div>

    <.stat_grid cols="4">
      <.stat_card
        label="Calls to a model"
        value={format_number(@report.total.calls)}
        icon="hero-chat-bubble-left-right"
        icon_class="text-accent-violet"
      />
      <.stat_card
        label="Tokens"
        value={format_tokens(@report.total.tokens)}
        icon="hero-document-text"
        icon_class="text-accent-amber"
      />
      <.stat_card
        label="Average call"
        value={format_cost(average(@report.total))}
        icon="hero-calculator"
        icon_class="text-accent-sky"
      />
      <.stat_card
        label="At this pace, the month"
        value={if @report.forecast, do: format_cost(@report.forecast), else: "—"}
        icon="hero-arrow-trending-up"
        icon_class="text-accent-emerald"
      />
    </.stat_grid>

    <.hint :if={@report.total.unpriced > 0} tone="warning" data-role="unpriced">
      {unpriced(@report.total.unpriced)} a model without a known price. They count as $0.00, so no
      limit stops them. Write the price of the model in its AI integration.
    </.hint>

    <div class="grid items-start gap-4 lg:grid-cols-2">
      <.breakdown
        :if={!@project}
        id="spending-projects"
        title="Projects"
        icon="hero-folder"
        icon_class="text-accent-blue"
        rows={@projects}
        empty="No project yet."
      />
      <.breakdown
        id="spending-flows"
        title="Flows"
        icon="hero-arrow-path"
        icon_class="text-accent-violet"
        rows={@flows}
        empty="No flow asks an AI model."
      >
        <:row_end :let={row}>
          <.button
            :if={@can_limit? && @this_month?}
            variant={if row.limit, do: "outline", else: "ghost-muted"}
            size="compact"
            class="min-w-16 justify-center"
            phx-click="edit_limit"
            phx-value-scope="flow"
            phx-value-id={row.key}
            data-role="flow-limit"
          >
            {if row.limit, do: format_cost(row.limit), else: "Limit"}
          </.button>
        </:row_end>
      </.breakdown>
      <.breakdown
        id="spending-interfaces"
        title="Chats and forms"
        icon="hero-chat-bubble-left-right"
        icon_class="text-accent-rose"
        rows={@interfaces}
        empty="Nobody used AI from a chat or a form in this month."
      />
      <.breakdown
        id="spending-operations"
        title="AI agents and documents"
        icon="hero-sparkles"
        icon_class="text-accent-amber"
        rows={@operations}
        empty="Nobody asked the AI to build or read something in this month."
      />
      <.breakdown
        id="spending-models"
        title="Models"
        icon="hero-cpu-chip"
        icon_class="text-accent-sky"
        rows={@models}
        empty="No model answered in this month."
      />
    </div>

    <p class="text-muted-caption">
      What a chat or a form spent is also in the flow behind it. The months follow the UTC time, and
      the prices are the ones of the model or of its integration: the bill of the provider can be a
      little different.
    </p>

    <.modal :if={@editing} show on_close="close_limit" title={"Limit of #{@editing.name}"}>
      <form id="limit-form" phx-submit="save_limit" class="space-y-4">
        <div>
          <label for="limit" class="mb-1.5 block text-sm font-medium">US dollars in a month</label>
          <div class="flex items-center gap-2">
            <span class="text-lg text-muted-foreground">$</span>
            <.inline_input
              id="limit"
              name="limit"
              value={LLM.cost_to_dollars(@editing.value)}
              placeholder="25.00"
              inputmode="decimal"
              autocomplete="off"
              phx-mounted={JS.focus()}
            />
          </div>
          <.hint :if={@editing.error} tone="error" class="mt-2">{@editing.error}</.hint>
        </div>
        <.hint icon="hero-shield-check-mini">
          The call that passes the limit ends, and the next one does not start. {stops(@editing.scope)}
        </.hint>
        <.hint icon="hero-bell-alert-mini">
          From 80% on, the pages of the project warn everybody.
        </.hint>
        <div class="flex justify-end gap-2">
          <.button
            :if={@editing.saved}
            type="button"
            variant="outline-destructive"
            phx-click="save_limit"
            phx-value-limit=""
          >
            Remove the limit
          </.button>
          <.button type="submit" variant="primary">Save</.button>
        </div>
      </form>
    </.modal>
    """
  end

  # ── Rows ─────────────────────────────────────────────────────

  defp project_row(project, org_path) do
    row(project, project.id, project.name, {"hero-folder", "accent-blue"},
      path: "#{org_path}/projects/#{project.slug}/settings/spending",
      note: limit_text(project.status)
    )
  end

  defp flow_row(flow, projects, assigns) do
    project = projects[flow.project_id]

    flow
    |> row(flow.id, flow.name, {"hero-arrow-path", "accent-violet"},
      path: "#{assigns.org_path}/projects/#{project.slug}/flows/#{flow.id}/edit",
      note: limit_text(flow.status) || (!assigns.project && project.name)
    )
    |> Map.put(:limit, flow.ai_limit_micros)
  end

  defp interface_row(interface, projects, org_path) do
    path = "#{org_path}/projects/#{projects[interface.project_id].slug}/#{interface.kind}s"

    look =
      if interface.kind == "chat",
        do: {"hero-chat-bubble-left-right", "accent-violet"},
        else: {"hero-clipboard-document-list", "accent-rose"}

    row(interface, interface.id, interface.name, look, path: "#{path}/#{interface.id}")
  end

  defp operation_row(operation) do
    {name, icon, color} =
      Map.get(@operations, operation.key, {operation.key, "hero-sparkles", "primary"})

    row(operation, operation.key, name, {icon, color})
  end

  defp model_row(model), do: row(model, model.key, model.key, {"hero-cpu-chip", "accent-sky"})

  defp row(totals, key, name, {icon, color}, options \\ []) do
    detail = "#{calls(totals.calls)} · #{format_tokens(totals.tokens)} tokens"

    %{
      key: key,
      name: name,
      icon: icon,
      color: color,
      amount: totals.cost,
      value: format_cost(totals.cost),
      detail: if(note = options[:note], do: "#{detail} · #{note}", else: detail),
      path: options[:path]
    }
  end

  # ── Text ─────────────────────────────────────────────────────

  defp limit_text(nil), do: nil
  defp limit_text(%{level: :reached}), do: "stopped at its limit"
  defp limit_text(status), do: "#{status.percent}% of its limit"

  defp left(%{level: :reached}), do: "AI stopped"
  defp left(status), do: "#{format_cost(status.limit - status.spent)} left"

  defp stops(:project), do: "The AI steps, the chats and the AI of the editors all stop."

  defp stops(:flow),
    do: "Only this flow stops asking the AI. The limit of the project also counts."

  defp unpriced(1), do: "1 call used"
  defp unpriced(count), do: "#{format_number(count)} calls used"

  defp calls(1), do: "1 call"
  defp calls(count), do: "#{format_number(count)} calls"

  defp day(date), do: Calendar.strftime(date, "%b %-d")

  defp average(%{calls: 0}), do: 0
  defp average(total), do: div(total.cost, total.calls)

  # ── Look of a limit ──────────────────────────────────────────

  defp fill(:ok), do: "bg-primary"
  defp fill(:near), do: "bg-warning"
  defp fill(:reached), do: "bg-destructive"

  defp track(:ok), do: "bg-primary/15"
  defp track(:near), do: "bg-warning/15"
  defp track(:reached), do: "bg-destructive/15"

  defp level_text(:ok), do: "text-accent-emerald"
  defp level_text(:near), do: "text-warning-foreground"
  defp level_text(:reached), do: "text-destructive"

  defp level_icon(:ok), do: "hero-check-circle"
  defp level_icon(:near), do: "hero-exclamation-triangle"
  defp level_icon(:reached), do: "hero-no-symbol"
end

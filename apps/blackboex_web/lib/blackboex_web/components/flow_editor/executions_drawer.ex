defmodule BlackboexWeb.Components.FlowEditor.ExecutionsDrawer do
  @moduledoc """
  Executions history drawer for the flow editor.
  Lists the executions of the flow by page, with a filter by status, and shows node-by-node
  detail when one is selected, with visual highlights pushed to the graph canvas.
  """

  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.FlowEditor.AiSteps
  import BlackboexWeb.Components.FlowEditor.RepairPanel
  import BlackboexWeb.Components.FlowEditor.StepList, only: [step_icon: 1]
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.CopyLink, only: [copy_button: 1]
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.FileChip
  import BlackboexWeb.Components.Shared.FilterTabs
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.StatusHelpers
  import BlackboexWeb.FlowLive.EditHelpers, only: [history_path: 2, history_path: 3]
  import BlackboexWeb.FlowLive.ExecutionHelpers

  alias BlackboexWeb.FlowLive.Debug

  alias Blackboex.Files
  alias Blackboex.FlowExecutions

  attr :show, :boolean, default: false
  attr :history, :map, default: nil, doc: "`filter`, `page`, `pages`, `counts` and `executions`"
  attr :history_days, :integer, default: nil, doc: "for how long the project keeps it"
  attr :flow_path, :string, required: true
  attr :flow, :map, required: true
  attr :selected_execution, :map, default: nil
  attr :related, :map, default: nil, doc: "`FlowExecutions.related/1` of the selected one"
  attr :expanded_exec_node, :string, default: nil
  attr :expanded, :boolean, default: false
  attr :node_names, :map, default: %{}
  attr :project_path, :string, required: true
  attr :version, :integer, default: nil, doc: "the version of the flow that the execution used"
  attr :rerun, :map, default: nil
  attr :running, :boolean, default: false
  attr :configure_url, :string, default: nil

  @spec executions_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def executions_drawer(%{show: false} = assigns) do
    ~H"""
    """
  end

  def executions_drawer(assigns) do
    ~H"""
    <.drawer
      title={if @selected_execution, do: "Execution", else: "History"}
      icon="hero-clock"
      icon_class="bg-sky-500/10 text-sky-500"
      on_back={@selected_execution && "deselect_execution"}
      on_expand="toggle_executions_drawer_expand"
      expanded={@expanded}
      on_close="close_executions_drawer"
      body_class={nil}
      data-testid="flow-executions-drawer"
    >
      <:note :if={@selected_execution}>
        <span class="text-xs font-mono text-muted-foreground">
          {short_id(@selected_execution.id)}
        </span>
      </:note>
      <%= if @selected_execution do %>
        <.execution_detail
          flow={@flow}
          execution={@selected_execution}
          related={@related}
          expanded_node={@expanded_exec_node}
          node_names={@node_names}
          project_path={@project_path}
          version={@version}
          rerun={@rerun}
          running={@running}
          configure_url={@configure_url}
        />
      <% else %>
        <.history
          history={@history}
          history_days={@history_days}
          flow_path={@flow_path}
          project_path={@project_path}
        />
      <% end %>
    </.drawer>
    """
  end

  # ── Execution list ────────────────────────────────────────────────────────

  @filters [
    {"all", "All", "hero-queue-list-mini", "text-accent-sky"},
    {"completed", "Completed", "hero-check-circle-mini", "text-accent-emerald"},
    {"failed", "Failed", "hero-x-circle-mini", "text-accent-red"},
    {"waiting", "Waiting", "hero-pause-circle-mini", "text-accent-amber"},
    {"running", "Running", "hero-arrow-path-mini", "text-accent-blue"}
  ]

  attr :history, :map, required: true
  attr :flow_path, :string, required: true
  attr :history_days, :integer, required: true
  attr :project_path, :string, required: true

  defp history(assigns) do
    assigns = assign(assigns, :filters, filters(assigns.history.counts, assigns.flow_path))

    ~H"""
    <div class="flex min-h-full flex-col">
      <div class="sticky top-0 z-10 border-b bg-card p-2">
        <.filter_tabs filters={@filters} active={@history.filter} label="Filter by status" />
      </div>
      <div class="flex-1">
        <.empty_state
          :if={@history.executions == []}
          class="rounded-none border-0 bg-transparent px-6"
          {nothing(@history.filter)}
        />
        <div :if={@history.executions != []} class="divide-y">
          <.execution_row :for={execution <- @history.executions} exec={execution} />
        </div>
      </div>
      <div class="sticky bottom-0 bg-card">
        <.pager
          page={@history.page}
          pages={@history.pages}
          path={&history_path(@flow_path, @history.filter, &1)}
        />
        <.link
          href={"#{@project_path}/settings"}
          class="flex items-center gap-1.5 border-t px-4 py-2 text-2xs text-muted-foreground hover:text-foreground"
          data-role="history-days"
        >
          <.icon name="hero-archive-box-micro" class="size-3 text-accent-violet" />
          <span class="flex-1">{kept(@history_days)}</span>
          <.icon name="hero-cog-6-tooth-micro" class="size-3" />
        </.link>
      </div>
    </div>
    """
  end

  attr :exec, :map, required: true

  defp execution_row(assigns) do
    ~H"""
    <button
      type="button"
      data-testid="flow-execution-row"
      data-execution-id={@exec.id}
      data-execution-status={@exec.status}
      class="w-full flex items-center gap-3 px-4 py-2.5 hover:bg-muted/30 transition-colors text-left"
      phx-click="select_execution"
      phx-value-id={@exec.id}
    >
      <div class={"size-2 rounded-full shrink-0 #{execution_status_dot(@exec.status)}"} />
      <div class="flex-1 min-w-0">
        <div class="flex items-center gap-1.5">
          <span class="text-xs font-mono font-medium">{short_id(@exec.id)}</span>
          <.badge variant="status" class={"gap-1 #{execution_status_classes(@exec.status)}"}>
            <.icon name={status_icon(@exec.status)} class="size-3" />
            {status_label(@exec.status)}
          </.badge>
        </div>
        <div class="text-2xs text-muted-foreground mt-0.5">
          <.local_time id={"execution-#{@exec.id}-at"} at={@exec.inserted_at} />
          <span :if={@exec.schedule_id} class="inline-flex items-center gap-1">
            · <.icon name="hero-calendar-days-micro" class="size-3 text-accent-cyan" /> Schedule
          </span>
          <span :if={@exec.failed_execution_id} class="inline-flex items-center gap-1">
            · <.icon name="hero-arrow-uturn-right-micro" class="size-3 text-accent-red" />
            Another flow failed
          </span>
          <span :if={@exec.source_execution_id} class="inline-flex items-center gap-1">
            · <.icon name="hero-arrow-path-micro" class="size-3 text-accent-emerald" /> Run again
          </span>
        </div>
      </div>
      <span class="text-xs font-mono text-muted-foreground shrink-0">
        {format_duration(@exec.duration_ms)}
      </span>
      <.icon name="hero-chevron-right-mini" class="size-3.5 text-muted-foreground/40 shrink-0" />
    </button>
    """
  end

  defp filters(counts, flow_path) do
    for {key, label, icon, icon_class} <- @filters do
      %{
        key: key,
        label: label,
        icon: icon,
        icon_class: icon_class,
        count: counts[key],
        path: history_path(flow_path, key)
      }
    end
  end

  defp nothing("all"),
    do: %{
      icon: "hero-clock",
      icon_class: "text-accent-sky",
      title: "No executions yet",
      description: "Run the flow to see its history here."
    }

  defp nothing("completed"),
    do: %{
      icon: "hero-check-circle",
      icon_class: "text-accent-emerald",
      title: "Nothing completed yet",
      description: "The runs that reach the end of the flow come here."
    }

  defp nothing("failed"),
    do: %{
      icon: "hero-shield-check",
      icon_class: "text-accent-emerald",
      title: "No failures",
      description: "When a run fails, you find here the step, the error and how to fix it."
    }

  defp nothing("waiting"),
    do: %{
      icon: "hero-pause-circle",
      icon_class: "text-accent-amber",
      title: "Nothing waits",
      description: "The runs that wait for a person or an event come here."
    }

  defp nothing("running"),
    do: %{
      icon: "hero-arrow-path",
      icon_class: "text-accent-blue",
      title: "Nothing runs now",
      description: "The runs that did not end yet come here."
    }

  defp kept(nil), do: "This project keeps everything"
  defp kept(days), do: "Kept for #{days} days"

  # ── Execution detail ──────────────────────────────────────────────────────

  attr :flow, :map, required: true
  attr :execution, :map, required: true
  attr :expanded_node, :string, default: nil
  attr :related, :map, required: true
  attr :node_names, :map, default: %{}
  attr :project_path, :string, required: true
  attr :version, :integer, required: true
  attr :rerun, :map, required: true
  attr :running, :boolean, required: true
  attr :configure_url, :string, required: true

  defp execution_detail(assigns) do
    assigns = assign(assigns, :asks, Enum.count(asks(assigns.execution)))

    ~H"""
    <div class="p-3 space-y-3">
      <%!-- Status summary --%>
      <div class="flex flex-wrap items-center gap-1.5">
        <.badge
          variant="status"
          class={"gap-1 #{execution_status_classes(@execution.status)}"}
          data-testid="flow-execution-status"
        >
          <.icon name={status_icon(@execution.status)} class="size-3" />
          {status_label(@execution.status)}
        </.badge>
        <span class="text-xs font-mono text-muted-foreground">
          {format_duration(@execution.duration_ms)}
        </span>
        <span class="text-2xs text-muted-foreground/70">
          <.local_time id="open-execution-at" at={@execution.inserted_at} />
        </span>
        <span
          :if={@version}
          class="inline-flex items-center gap-1 text-2xs text-muted-foreground"
          title="The version of the flow that ran"
          data-role="execution-version"
        >
          <.icon name="hero-square-3-stack-3d-micro" class="size-3 text-accent-amber" />
          Version {@version}
        </span>
      </div>

      <.link
        :if={@execution.source_execution_id}
        patch={"#{@project_path}/flows/#{@execution.flow_id}/edit?execution=#{@execution.source_execution_id}"}
        class="flex items-center gap-1.5 text-xs text-muted-foreground hover:text-foreground"
        data-role="execution-source"
      >
        <.icon name="hero-arrow-path-micro" class="size-3 text-accent-emerald" />
        Runs again the execution
        <span class="font-mono">{short_id(@execution.source_execution_id)}</span>
      </.link>

      <.execution_link
        :if={@related.started_by}
        execution={@related.started_by}
        project_path={@project_path}
        icon="hero-arrow-uturn-left-micro"
        data-role="execution-started-by"
      >
        {if @execution.failed_execution_id, do: "Runs because this flow failed:", else: "Runs inside"}
      </.execution_link>

      <.repair_panel
        execution={@execution}
        rerun={@rerun}
        running={@running}
        configure_url={@configure_url}
        quality_path={"#{@project_path}/flows/#{@execution.flow_id}/quality"}
      />

      <.link
        :if={@execution.kind == "case"}
        navigate={"#{@project_path}/flows/#{@execution.flow_id}/quality"}
        class="flex items-center gap-1.5 text-xs text-muted-foreground hover:text-foreground"
        data-role="execution-case"
      >
        <.icon name="hero-check-badge-micro" class="size-3 text-accent-violet" />
        A test of quality. Nothing outside the flow was called
      </.link>

      <.link
        :if={@asks > 0}
        navigate={"#{@project_path}/approvals"}
        data-role="execution-asks"
        class="flex items-center gap-2 rounded-lg border border-accent-sky/40 bg-accent-sky/10 px-3 py-2 text-xs font-medium hover:bg-accent-sky/15"
      >
        <.icon name="hero-hand-raised-mini" class="size-4 text-accent-sky" />
        <span class="flex-1">Waits for a person to decide</span>
        <.icon name="hero-arrow-right-mini" class="size-4 text-accent-sky" />
      </.link>

      <.event_wait :for={step <- event_waits(@execution)} flow={@flow} step={step} />

      <%!-- Input --%>
      <div>
        <div class="flex items-center gap-1 mb-1.5">
          <.icon name="hero-arrow-down-on-square-mini" class="size-3 text-accent-blue" />
          <span class="text-2xs font-medium text-muted-foreground uppercase tracking-wide">
            Input
          </span>
        </div>
        <.code_editor_field
          id={"exec-drawer-input-#{@execution.id}"}
          value={format_json(@execution.input)}
          max_height="max-h-[120px]"
          class="w-full rounded-lg"
        />
        <.file_chips files={Files.references(@execution.input)} size="sm" class="mt-2" />
      </div>

      <%!-- Output --%>
      <div :if={@execution.output}>
        <div class="flex items-center gap-1 mb-1.5">
          <.icon name="hero-arrow-up-on-square-mini" class="size-3 text-accent-emerald" />
          <span class="text-2xs font-medium text-muted-foreground uppercase tracking-wide">
            Output
          </span>
        </div>
        <.code_editor_field
          id={"exec-drawer-output-#{@execution.id}"}
          value={shown(@execution.output)}
          language={if is_binary(@execution.output), do: "text", else: "json"}
          max_height="max-h-[120px]"
          class="w-full rounded-lg"
        />
        <.file_chips files={Files.references(@execution.output)} size="sm" class="mt-2" />
      </div>

      <%!-- Node timeline --%>
      <div :if={@execution.node_executions != []}>
        <div class="flex items-center gap-1 mb-1.5">
          <.icon name="hero-queue-list-mini" class="size-3 text-accent-violet" />
          <span class="text-2xs font-medium text-muted-foreground uppercase tracking-wide">
            Steps
          </span>
        </div>
        <div class="rounded-lg border divide-y overflow-hidden">
          <div :for={ne <- @execution.node_executions}>
            <button
              type="button"
              data-testid="flow-execution-node-row"
              data-node-id={ne.node_id}
              data-node-type={ne.node_type}
              data-node-status={ne.status}
              class={"w-full flex items-center gap-2 px-3 py-2 hover:bg-muted/30 transition-colors text-left #{if @expanded_node == ne.node_id, do: "bg-muted/20", else: ""}"}
              phx-click="toggle_exec_node"
              phx-value-node-id={ne.node_id}
            >
              <.step_icon type={ne.node_type} class={ne.reused && "opacity-50"} />
              <span class="flex-1 text-xs font-medium truncate">
                {Map.get(@node_names, ne.node_id, ne.node_id)}
              </span>
              <span
                :if={ne.reused}
                class="flex shrink-0 items-center gap-1 text-2xs text-muted-foreground"
                data-role="reused"
              >
                <.icon name="hero-archive-box-micro" class="size-3" /> Saved
              </span>
              <span
                :if={ne.undone != nil}
                class={[
                  "flex shrink-0 items-center gap-1 text-2xs",
                  if(ne.undone, do: "text-muted-foreground", else: "text-accent-amber")
                ]}
                data-role="undone"
              >
                <.icon name="hero-arrow-uturn-left-micro" class="size-3" />
                {if ne.undone, do: "Undone", else: "Not undone"}
              </span>
              <div class={"size-1.5 rounded-full shrink-0 #{execution_status_dot(ne.status)}"} />
              <span class="text-2xs font-mono text-muted-foreground min-w-10 text-right shrink-0">
                {if ne.status == "skipped", do: "Skipped", else: format_duration(ne.duration_ms)}
              </span>
              <.icon
                name={
                  if @expanded_node == ne.node_id,
                    do: "hero-chevron-down-mini",
                    else: "hero-chevron-right-mini"
                }
                class="size-3 text-muted-foreground/40 shrink-0"
              />
            </button>
            <div :if={@expanded_node == ne.node_id} class="px-3 pb-3 pt-1 bg-muted/10 space-y-2">
              <div
                :if={ne.error}
                class="text-2xs text-destructive-foreground bg-destructive/10 rounded px-2 py-1 whitespace-pre-line break-words"
              >
                {ne.error}
              </div>
              <div
                :if={ne.undo_error}
                class="text-2xs text-accent-amber bg-accent-amber/10 rounded px-2 py-1"
              >
                What this step did is still there. {ne.undo_error}
              </div>
              <.execution_link
                :for={started <- started(@related, ne.node_id)}
                execution={started}
                project_path={@project_path}
                icon="hero-arrow-top-right-on-square-micro"
                data-role="execution-started"
              >
                Ran
              </.execution_link>
              <.ai_steps :if={ne.steps != []} steps={ne.steps} />
              <div :if={ne.output} class="space-y-1">
                <div class="flex items-center gap-1">
                  <.icon name="hero-arrow-up-on-square-mini" class="size-2.5 text-accent-emerald" />
                  <span class="text-2xs text-muted-foreground font-medium">Output</span>
                </div>
                <.code_editor_field
                  id={"exec-node-out-#{@execution.id}-#{ne.node_id}"}
                  value={format_json(ne.output)}
                  max_height="max-h-[120px]"
                  class="w-full rounded"
                />
                <.file_chips files={Files.references(ne.output["output"])} size="sm" />
              </div>
              <div class="flex gap-3 text-2xs text-muted-foreground/70">
                <span :if={ne.started_at}>Started:
                <.local_time id={"step-#{ne.id}-from"} at={ne.started_at} show="clock" /></span>
                <span :if={ne.finished_at}>Finished:
                <.local_time id={"step-#{ne.id}-until"} at={ne.finished_at} show="clock" /></span>
              </div>
              <div
                :if={
                  @execution.kind == "run" and @execution.status in ~w(completed failed) and
                    ne.status != "skipped"
                }
                class="flex flex-wrap gap-2 pt-1"
              >
                <.button
                  variant="outline"
                  size="compact"
                  phx-click="plan_run_again"
                  phx-value-node-id={ne.node_id}
                  data-role="run-again-from"
                >
                  <.icon name="hero-arrow-path" class="mr-1.5 size-3.5 text-accent-emerald" />
                  Run again from here
                </.button>
                <.button
                  :if={Debug.testable?(ne.node_type)}
                  variant="outline"
                  size="compact"
                  phx-click="test_step_of_execution"
                  phx-value-node-id={ne.node_id}
                  data-role="test-step"
                >
                  <.icon name="hero-beaker" class="mr-1.5 size-3.5 text-accent-teal" /> Test this step
                </.button>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>
    """
  end

  # The key of a flow that the AI called also has the position of the call
  defp started(%{started: started}, node_id),
    do: Enum.filter(started, &(&1.node_id |> String.split(":") |> hd() == node_id))

  attr :execution, :map, required: true
  attr :project_path, :string, required: true
  attr :icon, :string, required: true
  attr :rest, :global
  slot :inner_block, required: true

  defp execution_link(assigns) do
    ~H"""
    <.link
      navigate={"#{@project_path}/flows/#{@execution.flow_id}/edit?execution=#{@execution.id}"}
      class="flex items-center gap-1.5 text-xs text-muted-foreground hover:text-foreground"
      {@rest}
    >
      <.icon name={@icon} class="size-3 shrink-0 text-accent-indigo" />
      <span class="shrink-0">{render_slot(@inner_block)}</span>
      <span class="truncate font-medium text-foreground">{@execution.flow_name}</span>
      <span class="font-mono">{short_id(@execution.id)}</span>
      <span class={"size-1.5 shrink-0 rounded-full #{execution_status_dot(@execution.status)}"} />
    </.link>
    """
  end

  # A text, such as an answer of AI, is read as it is, and not as JSON with marks
  defp shown(text) when is_binary(text), do: text
  defp shown(data), do: format_json(data)

  attr :flow, :map, required: true
  attr :step, :map, required: true

  defp event_wait(assigns) do
    %{flow: flow, step: step} = assigns
    url = FlowExecutions.resume_url(flow, step.flow_execution_id, step.wait_event_type)
    assigns = assign(assigns, :url, url)

    ~H"""
    <div
      class="space-y-2 rounded-lg border border-accent-amber/40 bg-accent-amber/10 px-3 py-2 text-xs"
      data-role="execution-event"
    >
      <p class="flex items-center gap-2 font-medium">
        <.icon name="hero-bell-alert-mini" class="size-4 shrink-0 text-accent-amber" />
        <span class="min-w-0 break-words">Waits for the event “{@step.wait_event_type}”</span>
      </p>
      <p :if={@step.wait_until} class="flex items-center gap-2 text-muted-foreground">
        <.icon name="hero-clock-mini" class="size-4 shrink-0" />
        <span>
          Until <.local_time id={"wait-#{@step.id}-until"} at={@step.wait_until} />. Then it continues
          without the event
        </span>
      </p>
      <div class="flex items-center gap-2 rounded border bg-card px-2 py-1.5">
        <code class="min-w-0 flex-1 break-all text-2xs">{@url}</code>
        <.copy_button url={@url} label="Copy the address that continues it" />
      </div>
    </div>
    """
  end

  defp event_waits(execution),
    do:
      Enum.filter(
        execution.node_executions,
        &(&1.status == "halted" and &1.node_type == "webhook_wait")
      )

  defp asks(execution),
    do:
      Enum.flat_map(
        execution.node_executions,
        &Enum.filter(&1.approvals, fn a -> a.status == "pending" end)
      )
end

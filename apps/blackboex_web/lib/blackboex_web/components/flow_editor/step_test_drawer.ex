defmodule BlackboexWeb.Components.FlowEditor.StepTestDrawer do
  @moduledoc """
  Runs one step with what it received in a past execution. It opens beside the properties of the
  step, so a person changes it, runs it and sees the result without running the flow.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.AiSteps
  import BlackboexWeb.Components.FlowEditor.StepList, only: [step_icon: 1]
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.Disclosure
  import BlackboexWeb.Components.UI.InlineSelect
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.FlowLive.ExecutionHelpers

  attr :test, :map, required: true, doc: "from `FlowLive.Debug`, or `nil`"
  attr :running, :boolean, required: true
  attr :project_path, :string, required: true

  @spec step_test_drawer(map()) :: Phoenix.LiveView.Rendered.t()
  def step_test_drawer(%{test: nil} = assigns), do: ~H""

  def step_test_drawer(assigns) do
    ~H"""
    <.drawer
      title="Test this step"
      icon="hero-beaker"
      icon_class="bg-accent-teal/10 text-accent-teal"
      on_close="close_step_test"
      body_class="space-y-6 p-4"
      data-testid="flow-step-test-drawer"
    >
      <div class="flex items-center gap-2.5">
        <.step_icon type={@test.type} />
        <span class="truncate text-sm font-semibold">{@test.name}</span>
      </div>

      <.empty_state
        :if={@test.sources == []}
        icon="hero-archive-box"
        title="No data yet"
        description="A test uses what the step received in an execution. Run the flow once, at least until the step before this one."
        class="p-6"
      >
        <:actions>
          <.button variant="primary" size="sm" phx-click="open_run_drawer">
            <.icon name="hero-play" class="mr-1.5 size-4" /> Run the flow
          </.button>
        </:actions>
      </.empty_state>

      <%= if @test.sources != [] do %>
        <section class="space-y-3">
          <.section_heading icon="hero-arrow-down-on-square" icon_class="size-4 text-accent-blue">
            What it receives
          </.section_heading>
          <form id="step-test-source" phx-change="choose_step_data">
            <.inline_select
              name="source_id"
              value={@test.source.id}
              options={Enum.map(@test.sources, &{source_label(&1), &1.id})}
              aria-label="Execution that gives the data"
            />
          </form>
          <.data_view data={@test.input} />
          <.disclosure
            :if={@test.state != %{}}
            id={"step-test-state-#{@test.source.id}"}
            title="State"
            badge={to_string(map_size(@test.state))}
          >
            <.data_view data={@test.state} />
          </.disclosure>
        </section>

        <section class="space-y-3">
          <.hint :if={@test.calls_outside?} tone="warning" icon="hero-globe-alt-mini">
            This step acts outside the flow, and the test does it for real.
          </.hint>
          <.button
            variant="primary"
            size="sm"
            class="w-full"
            phx-click="run_step_test"
            disabled={@running}
            data-testid="flow-step-test-run"
          >
            <.icon
              name={if @running, do: "hero-arrow-path", else: "hero-play"}
              class={["mr-1.5 size-4", @running && "animate-spin"]}
            />
            {if @running, do: "Running...", else: "Run this step"}
          </.button>
          <.hint>Uses the step as it is on the canvas now, saved or not.</.hint>
        </section>

        <.outcome
          :if={@test.problem}
          tone="error"
          icon="hero-exclamation-triangle"
          title="The test could not start"
          data-role="step-test-problem"
        >
          {@test.problem}
        </.outcome>

        <.result :if={@test.result} test={@test} project_path={@project_path} />
      <% end %>
    </.drawer>
    """
  end

  attr :test, :map, required: true
  attr :project_path, :string, required: true

  defp result(assigns) do
    result = assigns.test.result
    node = Enum.find(result.node_executions, &(&1.node_id == assigns.test.node_id))
    assigns = assign(assigns, result: result, node: node, output: node && node.output)

    ~H"""
    <section
      class="space-y-3"
      id={"step-test-result-#{@result.id}"}
      data-role="step-test-result"
      data-status={@result.status}
    >
      <.outcome :if={@result.status == "completed"} tone="success" icon="hero-check" title="It works">
        Returned this in {format_duration(@node && @node.duration_ms)}.
      </.outcome>
      <.outcome :if={@result.status == "failed"} tone="error" icon="hero-x-mark" title="It fails">
        {@result.error}
      </.outcome>
      <.outcome
        :if={@result.status == "halted"}
        tone="warning"
        icon="hero-hand-raised"
        title="Waits for a person"
      >
        A tool of this step needs an approval.
        <:actions>
          <.button variant="outline" size="compact" navigate={"#{@project_path}/approvals"}>
            Open the approvals <.icon name="hero-arrow-right-mini" class="ml-1 size-3.5" />
          </.button>
        </:actions>
      </.outcome>

      <.ai_steps :if={@node && @node.steps != []} steps={@node.steps} />
      <.data_view :if={@result.status == "completed"} data={@output["output"]} />

      <.disclosure
        :if={@output && @output["state"] not in [nil, %{}]}
        id={"step-test-after-#{@result.id}"}
        title="State after it"
        badge={to_string(map_size(@output["state"]))}
      >
        <.data_view data={@output["state"]} />
      </.disclosure>
      <.disclosure
        :if={@test.before}
        id={"step-test-before-#{@result.id}"}
        title="What it did that time"
      >
        <.hint :if={@test.before.error} tone="error">{@test.before.error}</.hint>
        <.data_view :if={@test.before.output} data={@test.before.output["output"]} />
      </.disclosure>
    </section>
    """
  end

  defp source_label(execution) do
    "#{since(execution.inserted_at, DateTime.utc_now())} · #{execution.status} · #{short_id(execution.id)}"
  end
end

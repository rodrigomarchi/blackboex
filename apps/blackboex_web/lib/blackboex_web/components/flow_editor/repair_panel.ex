defmodule BlackboexWeb.Components.FlowEditor.RepairPanel do
  @moduledoc """
  What a person can do with an execution that ended: fix the flow with AI and run it again. Before
  it runs again, it shows which steps run and which ones keep their result.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.StepList
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Outcome

  alias Blackboex.LLM

  attr :execution, :map, required: true
  attr :rerun, :map, required: true, doc: "the plan of a new run, or `nil`"
  attr :running, :boolean, required: true
  attr :configure_url, :string, default: nil, doc: "set when the project has no AI integration"

  attr :quality_path, :string, required: true

  @spec repair_panel(map()) :: Phoenix.LiveView.Rendered.t()
  # To run a test again as real work would call the outside
  def repair_panel(%{execution: %{kind: kind}} = assigns) when kind != "run", do: ~H""

  def repair_panel(%{execution: %{status: status}} = assigns)
      when status not in ~w(completed failed),
      do: ~H""

  def repair_panel(%{rerun: %{}} = assigns) do
    assigns = assign(assigns, :calls?, Enum.any?(assigns.rerun.steps, &(&1.state == :calls)))

    ~H"""
    <.outcome
      icon="hero-play"
      title={if @rerun.name, do: "Run again from #{@rerun.name}", else: "Run again"}
      data-testid="flow-rerun-plan"
    >
      <p>With the same input, and the flow as it is saved now.</p>
      <.step_list steps={@rerun.steps} />
      <.hint :if={@calls?} tone="warning" icon="hero-globe-alt-mini">
        What they do outside the flow happens again.
      </.hint>
      <:actions>
        <.button
          variant="primary"
          size="compact"
          phx-click="run_again"
          disabled={@running}
          data-testid="flow-rerun-confirm"
        >
          <.icon
            name={if @running, do: "hero-arrow-path", else: "hero-play"}
            class={["mr-1.5 size-3.5", @running && "animate-spin"]}
          />
          {if @running, do: "Running...", else: "Run"}
        </.button>
        <.button
          variant="ghost-muted"
          size="compact"
          phx-click="cancel_run_again"
          disabled={@running}
        >
          Cancel
        </.button>
      </:actions>
    </.outcome>
    """
  end

  def repair_panel(%{execution: %{status: "failed"}} = assigns) do
    assigns = assign(assigns, :repair?, not LLM.no_answer?(assigns.execution.error))

    ~H"""
    <.outcome
      tone="error"
      icon="hero-exclamation-triangle"
      title="This execution failed"
      data-testid="flow-execution-error"
    >
      <p class="whitespace-pre-line break-words text-foreground">{@execution.error}</p>
      <:actions>
        <.button
          :if={@repair? and !@configure_url}
          variant="primary"
          size="compact"
          phx-click="fix_with_ai"
          data-testid="flow-fix-with-ai"
        >
          <.icon name="hero-sparkles" class="mr-1.5 size-3.5" /> Fix with AI
        </.button>
        <.button
          :if={@configure_url}
          variant="outline"
          size="compact"
          navigate={@configure_url}
          title="Fix with AI needs an AI integration"
        >
          <.icon name="hero-sparkles" class="mr-1.5 size-3.5 text-accent-violet" />
          Connect an AI to fix it
        </.button>
        <.run_again_button />
        <.make_test_button path={@quality_path} execution={@execution} />
      </:actions>
    </.outcome>
    """
  end

  def repair_panel(assigns) do
    ~H"""
    <div class="flex flex-wrap gap-2">
      <.run_again_button />
      <.make_test_button path={@quality_path} execution={@execution} />
    </div>
    """
  end

  defp make_test_button(assigns) do
    ~H"""
    <.button
      variant="outline"
      size="compact"
      navigate={"#{@path}/new?execution=#{@execution.id}"}
      title="A case of quality with this input"
      data-testid="flow-make-test"
    >
      <.icon name="hero-check-badge" class="mr-1.5 size-3.5 text-accent-violet" /> Make a test
    </.button>
    """
  end

  defp run_again_button(assigns) do
    ~H"""
    <.button
      variant="outline"
      size="compact"
      phx-click="plan_run_again"
      data-testid="flow-run-again"
    >
      <.icon name="hero-arrow-path" class="mr-1.5 size-3.5 text-accent-emerald" /> Run again
    </.button>
    """
  end
end

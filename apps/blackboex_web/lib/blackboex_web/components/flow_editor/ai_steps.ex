defmodule BlackboexWeb.Components.FlowEditor.AiSteps do
  @moduledoc """
  What an AI node did, step by step: what the model wrote, the tools it used, with their
  arguments and results, and the approvals.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Shared.DashboardHelpers, only: [format_cost: 1]
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.FlowLive.ExecutionHelpers

  attr :steps, :list, required: true

  @spec ai_steps(map()) :: Phoenix.LiveView.Rendered.t()
  def ai_steps(assigns) do
    assigns = assign(assigns, :total, total(assigns.steps))

    ~H"""
    <div data-role="ai-steps">
      <ol class="space-y-3 border-l border-border pl-4">
        <li
          :for={step <- @steps}
          class="relative"
          data-role="ai-step"
          data-kind={step.kind}
          data-status={step.status}
        >
          <span class={[
            "absolute -left-[1.625rem] top-0 flex size-5 items-center justify-center rounded-full bg-card ring-1 ring-border",
            look(step).color
          ]}>
            <.icon name={look(step).icon} class="size-3" />
          </span>
          <.step step={step} />
        </li>
      </ol>
      <p class="mt-3 text-2xs tabular-nums text-muted-foreground">{@total}</p>
    </div>
    """
  end

  attr :step, :map, required: true

  defp step(%{step: %{kind: "tool"}} = assigns) do
    ~H"""
    <details class="group" open={@step.status == "failed"}>
      <summary class="flex cursor-pointer list-none items-center gap-1.5 text-xs">
        <span class="truncate font-mono font-medium">{@step.name}</span>
        <span class={["shrink-0 text-2xs", look(@step).color]}>{state(@step)}</span>
        <span class="ml-auto shrink-0 font-mono text-2xs text-muted-foreground">
          {if @step.duration_ms, do: format_duration(@step.duration_ms)}
        </span>
        <.icon
          name="hero-chevron-right-mini"
          class="size-3 shrink-0 text-muted-foreground/60 transition-transform group-open:rotate-90"
        />
      </summary>
      <div class="mt-2 space-y-2">
        <.data_view data={@step.arguments} />
        <p :if={@step.error} class="rounded bg-destructive/10 px-2 py-1 text-xs">{@step.error}</p>
        <.data_view data={@step.result} />
      </div>
    </details>
    """
  end

  defp step(%{step: %{kind: "answer"}} = assigns) do
    ~H"""
    <.data_view data={@step.result} />
    """
  end

  defp step(assigns) do
    ~H"""
    <p :if={@step.text not in [nil, ""]} phx-no-format class="whitespace-pre-wrap break-words text-xs">{@step.text}</p>
    <p :if={@step.text in [nil, ""]} class="text-xs text-muted-foreground">Chose what to use</p>
    """
  end

  defp look(%{kind: "model"}), do: %{icon: "hero-sparkles-micro", color: "text-accent-purple"}
  defp look(%{kind: "answer"}), do: %{icon: "hero-table-cells-micro", color: "text-accent-purple"}
  defp look(%{status: "failed"}), do: %{icon: "hero-x-mark-micro", color: "text-destructive"}

  defp look(%{status: "completed"}),
    do: %{icon: "hero-check-micro", color: "text-accent-emerald"}

  defp look(%{approval: %{status: "pending"}}),
    do: %{icon: "hero-hand-raised-micro", color: "text-accent-sky"}

  defp look(_running), do: %{icon: "hero-arrow-path-micro", color: "text-accent-amber"}

  defp state(%{status: "completed", approval: %{status: "approved"}}), do: "approved"
  defp state(%{status: "completed"}), do: nil
  defp state(%{approval: %{status: status}}) when status in ~w(rejected expired), do: status
  defp state(%{status: "failed"}), do: "failed"
  defp state(%{approval: %{status: "pending"}}), do: "waits for approval"
  defp state(_running), do: "running"

  defp total(steps) do
    tokens = steps |> Enum.map(&((&1.input_tokens || 0) + (&1.output_tokens || 0))) |> Enum.sum()
    cost = steps |> Enum.map(&(&1.cost_micros || 0)) |> Enum.sum()
    "#{tokens} tokens#{if cost > 0, do: " · #{format_cost(cost)}"}"
  end
end

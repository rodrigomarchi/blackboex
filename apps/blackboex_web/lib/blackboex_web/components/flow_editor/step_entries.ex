defmodule BlackboexWeb.Components.FlowEditor.StepEntries do
  @moduledoc """
  What a step receives when more than one step comes to it. With only one there is nothing to
  explain, and it shows nothing.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.FlowEditor.StepList, only: [step_icon: 1]
  import BlackboexWeb.Components.Shared.InlineCode

  attr :entries, :map, required: true, doc: "from `FlowExecutor.entries/2`, with `steps`"

  @spec step_entries(map()) :: Phoenix.LiveView.Rendered.t()
  def step_entries(%{entries: %{steps: [_, _ | _]}} = assigns) do
    ~H"""
    <section
      class="space-y-2.5 rounded-lg border bg-muted/30 p-3"
      data-role="step-entries"
      data-arrives={@entries.arrives}
    >
      <h3 class="flex items-center gap-1.5 text-sm font-medium">
        <.icon name="hero-arrows-pointing-in" class="size-4 text-accent-violet" />
        {length(@entries.steps)} steps come here
      </h3>
      <p :if={@entries.arrives == :one} class="text-muted-caption">
        A decision before this step lets only one of them arrive.
        <.inline_code>input</.inline_code>
        is its result.
      </p>
      <p :if={@entries.arrives == :many} class="text-muted-caption">
        This step waits for all of them.
        <.inline_code>input</.inline_code>
        has the result of each
        one, and the ones that did not run are not there.
      </p>
      <ul class="space-y-1.5">
        <li :for={step <- @entries.steps} class="flex items-center gap-2 text-xs">
          <.step_icon type={step.type} />
          <span class="min-w-0 flex-1 truncate">{step.name}</span>
          <.inline_code :if={@entries.arrives == :many} class="shrink-0">
            {"{{input.#{step.id}}}"}
          </.inline_code>
        </li>
      </ul>
    </section>
    """
  end

  def step_entries(assigns), do: ~H""
end

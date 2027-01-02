defmodule BlackboexWeb.Components.FlowEditor.FlowChanges do
  @moduledoc """
  What is different between two definitions of a flow, from `Blackboex.Flows.changes/2`: the
  steps, with the lines of each field, and the connections.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.FlowEditor.StepList, only: [step_icon: 1]
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.StatChip
  import BlackboexWeb.Components.Shared.TextDiff
  import BlackboexWeb.FlowLive.ExecutionHelpers, only: [node_icon: 1]

  @looks %{
    added: {"New", "hero-plus-micro", "bg-success/15 text-success-foreground"},
    removed: {"Removed", "hero-minus-micro", "bg-destructive/15 text-destructive"},
    changed: {"Changed", "hero-pencil-micro", "bg-accent-amber/15 text-accent-amber"}
  }

  # What a person reads in the properties of a step is not the name of the field
  @fields %{
    "code" => "Code",
    "undo_code" => "If a later step fails",
    "url" => "URL",
    "body_template" => "Body",
    "max_retries" => "Retries",
    "timeout_ms" => "Time limit (ms)",
    "duration_ms" => "How long (ms)",
    "skip_condition" => "Skip when"
  }

  attr :id, :string, required: true
  attr :changes, :map, required: true

  @spec flow_changes(map()) :: Phoenix.LiveView.Rendered.t()
  def flow_changes(%{changes: %{steps: [], connections: []}} = assigns) do
    ~H"""
    <.empty_state
      compact
      title="Both do the same"
      description={if @changes.moved > 0, do: "Only the place of some steps on the canvas changed."}
    />
    """
  end

  def flow_changes(assigns) do
    assigns = assign(assigns, :looks, @looks)

    ~H"""
    <div id={@id} class="space-y-3" data-role="flow-changes">
      <div
        :for={step <- @changes.steps}
        class="overflow-hidden rounded-lg border bg-card"
        data-role="changed-step"
        data-node-id={step.id}
        data-change={step.change}
      >
        <% {label, icon, class} = @looks[step.change] %>
        <div class="flex items-center gap-2.5 px-3 py-2">
          <.step_icon type={step.type} />
          <span class={[
            "min-w-0 flex-1 truncate text-sm font-medium",
            step.change == :removed && "text-muted-foreground line-through"
          ]}>
            {step.name || node_icon(step.type).label}
          </span>
          <.badge variant="status" size="xs" class={"gap-1 " <> class}>
            <.icon name={icon} class="size-3" /> {label}
          </.badge>
        </div>
        <div :if={fields(step) != []} class="space-y-3 border-t p-3">
          <div :for={field <- fields(step)}>
            <p class="mb-1 text-2xs font-medium uppercase tracking-wide text-muted-foreground">
              {field_label(field.name)}
            </p>
            <.text_diff lines={field.lines} />
          </div>
        </div>
      </div>

      <div
        :if={@changes.connections != []}
        class="overflow-hidden rounded-lg border bg-card"
        data-role="changed-connections"
      >
        <p class="flex items-center gap-2 px-3 py-2 text-sm font-medium">
          <.icon name="hero-link" class="size-4 text-accent-sky" /> Connections
        </p>
        <ul class="divide-y border-t">
          <li
            :for={connection <- @changes.connections}
            class="flex items-center gap-2 px-3 py-1.5 text-xs"
            data-change={connection.change}
          >
            <% {_label, icon, class} = @looks[connection.change] %>
            <span class={["flex size-4 shrink-0 items-center justify-center rounded", class]}>
              <.icon name={icon} class="size-3" />
            </span>
            <span class="truncate">{connection.from}</span>
            <.icon name="hero-arrow-right-micro" class="size-3 shrink-0 text-muted-foreground" />
            <span class="truncate">{connection.to}</span>
          </li>
        </ul>
      </div>
    </div>
    """
  end

  attr :changes, :map, required: true

  @doc "How much changed, in a line."
  @spec changes_summary(map()) :: Phoenix.LiveView.Rendered.t()
  def changes_summary(assigns) do
    counts = Enum.frequencies_by(assigns.changes.steps, & &1.change)

    assigns =
      assign(
        assigns,
        :counts,
        for(kind <- [:added, :changed, :removed], count = counts[kind], do: {@looks[kind], count})
      )

    ~H"""
    <div class="flex flex-wrap gap-1.5" data-role="changes-summary">
      <.stat_chip
        :for={{{label, icon, _class}, count} <- @counts}
        icon={icon}
        label={label}
        value={count}
      />
    </div>
    """
  end

  # A new step shows what it has. Its name is in the title
  defp fields(step),
    do: Enum.reject(step.fields, &(&1.name == "name" and step.change != :changed))

  defp field_label(name),
    do: Map.get(@fields, name) || name |> String.replace("_", " ") |> String.capitalize()
end

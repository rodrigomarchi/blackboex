defmodule BlackboexWeb.Components.FlowEditor.TransferPlan do
  @moduledoc """
  What a flow takes with it to another project or to a file, from `Blackboex.Flows.pack/1` and
  `Blackboex.Flows.plan_transfer/2`: what is new there, what changes, and what is missing.
  """
  use BlackboexWeb, :html

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.FlowEditor.FlowChanges
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.InlineCode
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Shared.TextDiff
  import BlackboexWeb.Components.Tables.TableFormat

  @kinds %{
    "flow" => {"Flow", "hero-arrow-path", "accent-violet"},
    "api" => {"API", "hero-cube", "accent-blue"},
    "table" => {"Table", "hero-table-cells", "accent-teal"},
    "knowledge" => {"Documents", "hero-book-open", "accent-sky"}
  }

  @actions %{
    create: {"New", "hero-plus-micro", "bg-success/15 text-success-foreground"},
    update: {"Changes", "hero-pencil-micro", "bg-accent-amber/15 text-accent-amber"},
    same: {"Already there", "hero-check-micro", "bg-muted text-muted-foreground"},
    conflict: {"Does not fit", "hero-x-mark-micro", "bg-destructive/15 text-destructive"}
  }

  attr :title, :string, required: true
  attr :from, :string, required: true, doc: "the project or the file"
  attr :from_icon, :string, default: "hero-folder-open"
  attr :to, :string, required: true
  attr :to_icon, :string, default: "hero-folder-open"

  @doc "Where the flow is and where it goes, in one line."
  @spec transfer_route(map()) :: Phoenix.LiveView.Rendered.t()
  def transfer_route(assigns) do
    ~H"""
    <div
      class="flex flex-wrap items-center gap-3 rounded-xl border bg-linear-to-r from-accent-violet/10 to-accent-emerald/10 px-4 py-3"
      data-role="transfer-route"
    >
      <.icon_badge icon="hero-arrow-path" color="accent-violet" size="md" />
      <p class="min-w-0 flex-1 truncate text-sm font-semibold">{@title}</p>
      <div class="flex items-center gap-2 text-xs">
        <span class="inline-flex items-center gap-1.5 rounded-full border bg-card px-3 py-1.5">
          <.icon name={@from_icon} class="size-3.5 text-accent-violet" /> {@from}
        </span>
        <.icon name="hero-arrow-long-right" class="size-5 text-muted-foreground" />
        <span class="inline-flex items-center gap-1.5 rounded-full border bg-card px-3 py-1.5 font-medium">
          <.icon name={@to_icon} class="size-3.5 text-accent-emerald" /> {@to}
        </span>
      </div>
    </div>
    """
  end

  attr :plan, :map, required: true, doc: "from `Flows.plan_transfer/2`"
  attr :base, :string, required: true, doc: "the address of the project that receives"

  @spec transfer_plan(map()) :: Phoenix.LiveView.Rendered.t()
  def transfer_plan(assigns) do
    ~H"""
    <div class="space-y-4" data-role="transfer-plan">
      <.panel variant="divided" padding="none" class="overflow-hidden">
        <.plan_item :for={item <- @plan.items} item={item} />
      </.panel>
      <.missing missing={@plan.missing} project={@plan.project} base={@base} />
    </div>
    """
  end

  attr :package, :map, required: true, doc: "from `Flows.pack/1`"

  @doc "The same list for a file, which does not know where it goes."
  @spec package_contents(map()) :: Phoenix.LiveView.Rendered.t()
  def package_contents(%{package: package} = assigns) do
    entries =
      for {kind, entries} <- [
            {"flow", package.flows},
            {"api", package.apis},
            {"table", package.tables},
            {"knowledge", package.collections}
          ],
          entry <- entries,
          do: %{kind: kind, entry: entry, action: nil, changes: nil}

    assigns = assign(assigns, :entries, entries)

    ~H"""
    <.panel variant="divided" padding="none" class="overflow-hidden" data-role="package-contents">
      <.plan_item :for={item <- @entries} item={item} />
    </.panel>
    """
  end

  # ── One thing of the list ────────────────────────────────────

  attr :item, :map, required: true

  defp plan_item(%{item: %{action: action}} = assigns) when action in [:update, :conflict] do
    ~H"""
    <details
      id={"plan-#{@item.kind}-#{@item.entry.slug}"}
      open={@item.action == :conflict}
      phx-mounted={JS.ignore_attributes("open")}
      class="group"
      data-role="plan-item"
      data-action={@item.action}
    >
      <summary class="flex cursor-pointer select-none list-none items-center gap-3 px-4 py-3 transition-colors hover:bg-muted/40 [&::-webkit-details-marker]:hidden">
        <.item_line item={@item} />
        <.icon
          name="hero-chevron-down-mini"
          class="size-4 shrink-0 text-muted-foreground transition-transform group-open:rotate-180"
        />
      </summary>
      <div class="border-t bg-muted/20 p-4"><.item_changes item={@item} /></div>
    </details>
    """
  end

  defp plan_item(assigns) do
    ~H"""
    <div class="flex items-center gap-3 px-4 py-3" data-role="plan-item" data-action={@item.action}>
      <.item_line item={@item} />
    </div>
    """
  end

  attr :item, :map, required: true

  defp item_line(assigns) do
    {label, icon, color} = @kinds[assigns.item.kind]

    assigns =
      assign(assigns, label: label, icon: icon, color: color, look: @actions[assigns.item.action])

    ~H"""
    <.icon_badge icon={@icon} color={@color} />
    <div class="min-w-0 flex-1">
      <p class="truncate text-sm font-medium">{@item.entry.name}</p>
      <p class="truncate text-muted-caption">{@label} · {about(@item)}</p>
    </div>
    <.badge :if={@look} variant="status" size="xs" class={"gap-1 " <> elem(@look, 2)}>
      <.icon name={elem(@look, 1)} class="size-3" /> {elem(@look, 0)}
    </.badge>
    """
  end

  defp about(%{kind: "flow", action: :update, changes: %{steps: steps}}) when steps != [],
    do: count(length(steps), "step") <> " different"

  defp about(%{kind: "flow", entry: entry}),
    do: count(length(entry.definition["nodes"] || []), "step")

  defp about(%{kind: "api", action: :update, changes: changes}),
    do: "#{count(length(changes), "part")} different"

  defp about(%{kind: "api", entry: entry}), do: count(length(entry.files), "file")

  defp about(%{kind: "table", action: :same}), do: "keeps its rows"

  defp about(%{kind: "table", action: :update}),
    do: "gets more, and keeps its rows"

  defp about(%{kind: "table", entry: entry}),
    do: "#{count(length(entry.columns), "column")}, without rows"

  defp about(%{kind: "knowledge", action: :same}), do: "keeps its documents"

  defp about(%{kind: "knowledge", entry: entry}),
    do: "in #{String.capitalize(entry.language || "english")}, without documents"

  defp count(1, name), do: "1 #{name}"
  defp count(number, name), do: "#{number} #{name}s"

  attr :item, :map, required: true

  defp item_changes(
         %{item: %{kind: "flow", changes: %{steps: [], connections: [], moved: 0}}} = assigns
       ) do
    ~H"""
    <.hint>Another flow runs when this one fails.</.hint>
    """
  end

  defp item_changes(%{item: %{kind: "flow"}} = assigns) do
    ~H"""
    <.flow_changes id={"changes-#{@item.entry.slug}"} changes={@item.changes} />
    """
  end

  defp item_changes(%{item: %{kind: "api"}} = assigns) do
    ~H"""
    <div class="space-y-3">
      <div :for={part <- @item.changes}>
        <p class="mb-1 font-mono text-2xs text-muted-foreground">{part.name}</p>
        <.text_diff lines={part.lines} />
      </div>
    </div>
    """
  end

  defp item_changes(%{item: %{action: :conflict}} = assigns) do
    ~H"""
    <ul class="space-y-1.5">
      <li :for={conflict <- @item.changes} class="flex flex-wrap items-center gap-1.5 text-xs">
        <.inline_code>{conflict.column}</.inline_code>
        is there as <.type_icon type={conflict.type} /> {column_label(conflict.type)}, and the flow
        needs <.type_icon type={conflict.needs} /> {column_label(conflict.needs)}
      </li>
    </ul>
    <.hint class="mt-3">
      Change the type of the column there, or give that table another name.
    </.hint>
    """
  end

  defp item_changes(%{item: %{kind: "table"}} = assigns) do
    ~H"""
    <div class="space-y-3 text-xs">
      <div :if={@item.changes.columns != []}>
        <p class="mb-1.5 text-muted-foreground">New columns, empty in the rows of there</p>
        <.column_chips columns={@item.changes.columns} max={20} />
      </div>
      <p :for={column <- @item.changes.options}>
        New options in <.inline_code>{column.name}</.inline_code>: {Enum.join(column.options, ", ")}
      </p>
    </div>
    """
  end

  # ── What is missing ──────────────────────────────────────────

  attr :missing, :map, required: true
  attr :project, :map, required: true
  attr :base, :string, required: true

  defp missing(%{missing: %{env: [], ai: false, steps: []}} = assigns), do: ~H""

  defp missing(assigns) do
    ~H"""
    <.outcome
      tone="warning"
      icon="hero-puzzle-piece"
      title={"What #{@project.name} still needs"}
      data-role="transfer-missing"
    >
      <div :if={@missing.env != []} class="space-y-1.5" data-role="missing-env">
        <p>
          The value of <.link navigate={"#{@base}/settings/env-vars"} class="link-primary">{if length(@missing.env) == 1, do: "this variable", else: "these variables"}</.link>.
          A value never travels with a flow.
        </p>
        <p class="flex flex-wrap gap-1.5">
          <.inline_code :for={name <- @missing.env}>{name}</.inline_code>
        </p>
      </div>
      <p :if={@missing.ai} data-role="missing-ai">
        An <.link navigate={"#{@base}/settings/integrations"} class="link-primary">AI provider</.link>, for
        the AI steps.
      </p>
      <p :for={step <- @missing.steps} data-role="missing-step">
        A choice in the step <strong>{step.step}</strong> of {step.flow}: what it used no longer
        exists.
      </p>
    </.outcome>
    """
  end
end

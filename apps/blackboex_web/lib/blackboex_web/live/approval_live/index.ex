defmodule BlackboexWeb.ApprovalLive.Index do
  @moduledoc """
  What the flows of a project wait for a person to decide, and the last decisions. A new
  approval appears by itself: `Hooks.PendingApprovals` lets `:approvals_changed` arrive here.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.EmptyState
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.Markdown
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.Tables.TableChange
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.InlineTextarea
  import BlackboexWeb.Components.UI.SectionHeading

  alias Blackboex.Approvals
  alias Blackboex.FlowSchedules
  alias Blackboex.Tables

  # Only the times on the screen change
  @refresh_ms 30_000

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket), do: :timer.send_interval(@refresh_ms, :tick)

    {:ok,
     socket
     |> assign(
       page_title: "Approvals",
       timezone: BlackboexWeb.ViewerTimezone.get(socket),
       base: project_path(socket.assigns.current_scope, ""),
       notes: %{}
     )
     |> load()}
  end

  @impl true
  def handle_info(:approvals_changed, socket), do: {:noreply, load(socket)}
  def handle_info(:tick, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("note", %{"approval_id" => id, "note" => note}, socket),
    do: {:noreply, assign(socket, :notes, Map.put(socket.assigns.notes, id, note))}

  def handle_event("decide", %{"approval_id" => id, "decision" => decision} = params, socket)
      when decision in ~w(approved rejected) do
    %{user: user, project: project} = socket.assigns.current_scope
    choice = if decision == "approved", do: :approved, else: :rejected

    result =
      with %{} = approval <- Approvals.get(project.id, id),
           do: Approvals.decide(approval, user, choice, params)

    {kind, message} =
      case result do
        {:ok, approval} -> {:info, "#{String.capitalize(decision)}: #{approval.title}"}
        {:error, %Ecto.Changeset{}} -> {:error, "The note is too long."}
        _gone -> {:error, "This approval is already closed."}
      end

    {:noreply, socket |> put_flash(kind, message) |> load()}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-hand-raised" icon_class="text-accent-sky" title="Approvals">
      <:actions :if={@pending != []}>
        <span class="text-xs text-muted-foreground" data-role="pending-count">
          <span class="font-semibold tabular-nums text-foreground">{length(@pending)}</span> waiting
        </span>
      </:actions>
    </.page_header>

    <.page>
      <.empty_state
        :if={@pending == []}
        icon="hero-hand-raised"
        icon_class="text-accent-sky"
        title="Nothing waits for you"
        description="A flow stops here when it reaches an Approval step, or when its AI wants to use a tool that needs a person first."
      >
        <:actions>
          <.button variant="outline" navigate={"#{@base}/flows"}>See the flows</.button>
        </:actions>
      </.empty_state>

      <div class="space-y-4">
        <.pending_approval
          :for={approval <- @pending}
          approval={approval}
          table={@tables[approval.id]}
          base={@base}
          now={@now}
          note={@notes[approval.id]}
        />
      </div>

      <section :if={@closed != []} class="space-y-3 pt-2">
        <.section_heading icon="hero-clock" icon_class="size-4 text-muted-foreground">
          Decided
        </.section_heading>
        <.panel variant="divided" padding="none">
          <.closed_approval
            :for={{approval, local} <- @closed}
            approval={approval}
            base={@base}
            time={moment(local, @today)}
          />
        </.panel>
      </section>
    </.page>
    """
  end

  attr :approval, :map, required: true
  attr :table, :map, default: nil, doc: "the one that the AI wants to change"
  attr :base, :string, required: true
  attr :now, :any, required: true
  attr :note, :string, default: nil

  defp pending_approval(assigns) do
    assigns = assign(assigns, :look, look(assigns.approval))

    ~H"""
    <.panel
      padding="none"
      class="overflow-hidden"
      data-role="approval"
      data-id={@approval.id}
    >
      <div class="flex items-start gap-4 px-5 pt-5">
        <.icon_badge icon={@look.icon} color={@look.color} size="md" />
        <div class="min-w-0 flex-1">
          <h2 class="text-sm font-semibold leading-snug">{@approval.title}</h2>
          <p class="mt-0.5 text-xs text-muted-foreground">
            <.link navigate={execution_path(@base, @approval)} class="hover:underline">
              {@approval.flow_execution.flow.name}
            </.link>
            · {since(@approval.inserted_at, @now)}
          </p>
        </div>
        <.hint
          :if={@approval.expires_at}
          icon="hero-clock-mini"
          tone={
            if DateTime.diff(@approval.expires_at, @now, :hour) < 1, do: "warning", else: "default"
          }
        >
          Expires {until(@approval.expires_at, @now)}
        </.hint>
      </div>

      <div class="space-y-3 px-5 py-4 sm:pl-[4.75rem]">
        <p :if={@look.about} class="text-sm text-muted-foreground">{@look.about}</p>
        <.markdown
          :if={@approval.message not in [nil, ""]}
          content={@approval.message}
          class="chat-markdown text-sm leading-relaxed"
          breaks
        />
        <.table_change :if={@table} table={@table} change={@approval.payload} />
        <.data_view :if={!@table} data={Tables.written(@approval.payload)} />
        <div :if={@approval.token} class="space-y-1.5 pt-1" data-role="approval-link">
          <.copy_link url={Approvals.page_url(@approval)} />
          <.hint icon="hero-user-mini">
            A person without an account can decide with this link. The flow of the step sends it.
          </.hint>
        </div>
      </div>

      <form
        id={"approval-#{@approval.id}"}
        phx-change="note"
        phx-submit="decide"
        class="flex flex-col gap-3 border-t bg-muted/20 px-5 py-3 sm:flex-row sm:items-center sm:pl-[4.75rem]"
      >
        <input type="hidden" name="approval_id" value={@approval.id} />
        <.inline_textarea
          name="note"
          value={@note}
          rows="1"
          maxlength="2000"
          placeholder="Add a note (optional)"
          aria-label="Note"
          phx-debounce="300"
          class="min-w-0 flex-1"
        />
        <div class="flex shrink-0 gap-2">
          <.button type="submit" variant="outline" name="decision" value="rejected">
            <.icon name="hero-x-mark" class="size-4" /> Reject
          </.button>
          <.button type="submit" variant="primary" name="decision" value="approved">
            <.icon name="hero-check" class="size-4" /> Approve
          </.button>
        </div>
      </form>
    </.panel>
    """
  end

  attr :approval, :map, required: true
  attr :base, :string, required: true
  attr :time, :string, required: true

  defp closed_approval(assigns) do
    assigns = assign(assigns, :result, result(assigns.approval.status))

    ~H"""
    <div
      class="flex items-start gap-3 px-5 py-3"
      data-role="closed-approval"
      data-status={@approval.status}
    >
      <.icon name={@result.icon} class={["mt-0.5 size-4 shrink-0", @result.color]} />
      <div class="min-w-0 flex-1">
        <p class="truncate text-sm font-medium">{@approval.title}</p>
        <p class="truncate text-xs text-muted-foreground">
          {@result.label}{if name = Approvals.decided_by(@approval), do: " by #{name}"} ·
          <span :if={@approval.decided_by_name}>with the link ·</span>
          <.link navigate={execution_path(@base, @approval)} class="hover:underline">
            {@approval.flow_execution.flow.name}
          </.link>
        </p>
        <p
          :if={@approval.note not in [nil, ""]}
          phx-no-format
          class="mt-1 whitespace-pre-wrap text-xs"
        >{@approval.note}</p>
      </div>
      <span class="shrink-0 text-xs text-muted-foreground">{@time}</span>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(socket) do
    %{current_scope: %{project: project}, timezone: timezone} = socket.assigns
    closed = Approvals.list_closed(project.id)
    pending = Approvals.list_pending(project.id)
    now = DateTime.utc_now()

    [local_now | locals] =
      FlowSchedules.to_local([now | Enum.map(closed, & &1.decided_at)], timezone)

    assign(socket,
      pending: pending,
      tables: Map.new(pending, &{&1.id, table(&1, project)}),
      closed: Enum.zip(closed, locals),
      now: now,
      today: NaiveDateTime.to_date(local_now)
    )
  end

  defp table(%{node_step: %{target_type: "table", target_id: id}}, project),
    do: Tables.get(project.id, id)

  defp table(_approval, _project), do: nil

  defp execution_path(base, %{flow_execution: execution}),
    do: "#{base}/flows/#{execution.flow_id}/edit?execution=#{execution.id}"

  defp look(%{node_step: %{target_type: "api"}}) do
    %{
      icon: "hero-cube",
      color: "accent-blue",
      about: "The AI of this flow wants to call this API with:"
    }
  end

  defp look(%{node_step: %{target_type: "flow"}}) do
    %{
      icon: "hero-arrow-path-rounded-square",
      color: "accent-violet",
      about: "The AI of this flow wants to run this flow with:"
    }
  end

  defp look(%{node_step: %{target_type: "table"}}) do
    %{
      icon: "hero-table-cells",
      color: "accent-teal",
      about: "The AI of this flow wants to change this table:"
    }
  end

  defp look(_node), do: %{icon: "hero-hand-raised", color: "accent-sky", about: nil}

  defp result("approved"),
    do: %{label: "Approved", icon: "hero-check-circle-mini", color: "text-accent-emerald"}

  defp result("rejected"),
    do: %{label: "Rejected", icon: "hero-x-circle-mini", color: "text-destructive"}

  defp result("expired"),
    do: %{label: "Expired", icon: "hero-clock-mini", color: "text-muted-foreground"}
end

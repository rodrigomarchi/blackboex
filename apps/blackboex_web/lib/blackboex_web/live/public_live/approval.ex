defmodule BlackboexWeb.PublicLive.Approval do
  @moduledoc """
  What a flow asks a person without an account, in its own address. It shows only what the step
  says, and never the data of the flow. To open it decides nothing, because the programs that read
  emails open each link.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.FormField
  import BlackboexWeb.Components.Interfaces.PublicFrame
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.Markdown
  import BlackboexWeb.Components.TimeFormat

  alias Blackboex.Approvals

  # The time can end while the page is open
  @refresh_ms 30_000

  @impl true
  def mount(%{"token" => token}, _session, socket) do
    approval = Approvals.get_by_token(token)

    if approval && connected?(socket) do
      Approvals.subscribe(approval.project_id)
      :timer.send_interval(@refresh_ms, :tick)
    end

    {:ok,
     socket
     |> assign(token: token, form: approval && decision_form(approval))
     |> put_approval(approval)}
  end

  @impl true
  def handle_event("change", %{"answer" => answer}, socket),
    do: {:noreply, assign(socket, form: decision_form(socket.assigns.approval, answer))}

  def handle_event("decide", %{"decision" => decision, "answer" => answer}, socket)
      when decision in ~w(approved rejected) do
    choice = if decision == "approved", do: :approved, else: :rejected

    case Approvals.decide(socket.assigns.approval, :visitor, choice, answer) do
      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: answer_form(changeset))}

      # Somebody can decide first, and the page says it
      _closed ->
        {:noreply, reload(socket)}
    end
  end

  def handle_event("decide", _params, socket), do: {:noreply, socket}

  @impl true
  def handle_info(message, socket) when message in [:approvals_changed, :tick],
    do: {:noreply, reload(socket)}

  @impl true
  def render(%{approval: nil} = assigns) do
    ~H"""
    <.closed_door state={:missing} name="approval" />
    """
  end

  def render(assigns) do
    ~H"""
    <.public_frame id="public-approval-frame" color="blue" class="min-h-screen px-4 pt-10 sm:pt-16">
      <main class="mx-auto w-full max-w-xl flex-1 space-y-4" data-status={@status}>
        <div class="flex items-center gap-3">
          <.icon_badge icon="hero-hand-raised" color="accent-sky" size="md" />
          <div class="min-w-0">
            <p class="truncate text-sm font-semibold">{@approval.organization.name}</p>
            <p class="text-xs text-muted-foreground">asks for your decision</p>
          </div>
        </div>

        <.sheet title={@approval.title}>
          <.markdown
            :if={@approval.message not in [nil, ""]}
            content={@approval.message}
            class="chat-markdown text-sm leading-relaxed"
            breaks
          />
          <.decision :if={@status == "pending"} form={@form} approval={@approval} now={@now} />
          <.ending :if={@status != "pending"} status={@status} approval={@approval} />
        </.sheet>
      </main>
      <.made_with />
    </.public_frame>
    """
  end

  attr :form, :map, required: true
  attr :approval, :map, required: true
  attr :now, :any, required: true

  defp decision(assigns) do
    ~H"""
    <.form
      for={@form}
      id="public-approval"
      phx-change="change"
      phx-submit="decide"
      class="space-y-5 border-t pt-6"
    >
      <%!-- Enter in a field uses the first button of a form: it must not decide --%>
      <button type="submit" disabled class="hidden" aria-hidden="true"></button>
      <.input
        field={@form[:decided_by_name]}
        label="Your name"
        autocomplete="name"
        maxlength="100"
        required
      />
      <.input
        field={@form[:note]}
        type="textarea"
        label="Note (optional)"
        rows="3"
        maxlength="2000"
        placeholder="A reason, a question or a change that you want"
      />
      <div class="grid gap-3 sm:grid-cols-2">
        <.button type="submit" variant="outline" name="decision" value="rejected">
          <.icon name="hero-x-mark" class="size-4" /> Reject
        </.button>
        <.button type="submit" variant="primary" name="decision" value="approved">
          <.icon name="hero-check" class="size-4" /> Approve
        </.button>
      </div>
      <.hint icon="hero-clock-mini">
        You can decide only once. This page closes {until(@approval.expires_at, @now)}.
      </.hint>
    </.form>
    """
  end

  attr :status, :string, required: true
  attr :approval, :map, required: true

  defp ending(%{status: status} = assigns) when status in ~w(approved rejected) do
    ~H"""
    <div class="border-t">
      <.notice
        icon={if @status == "approved", do: "hero-check", else: "hero-x-mark"}
        title={if @status == "approved", do: "Approved", else: "Rejected"}
        data-role="decided"
      >
        <p>
          <span :if={@approval.decided_by_name}>By {@approval.decided_by_name}.</span>
          {@approval.organization.name} has the decision. You can close this page.
        </p>
        <p :if={@approval.note not in [nil, ""]} class="whitespace-pre-line" phx-no-format>{@approval.note}</p>
      </.notice>
    </div>
    """
  end

  defp ending(%{status: "expired"} = assigns) do
    ~H"""
    <div class="border-t">
      <.notice icon="hero-clock" title="The time to decide ended" data-role="expired">
        Ask {@approval.organization.name} for a new link.
      </.notice>
    </div>
    """
  end

  defp ending(assigns) do
    ~H"""
    <div class="border-t">
      <.notice icon="hero-moon" title="A decision is no longer needed" data-role="cancelled">
        You can close this page.
      </.notice>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp reload(socket), do: put_approval(socket, Approvals.get_by_token(socket.assigns.token))

  defp put_approval(socket, approval) do
    assign(socket,
      page_title: if(approval, do: approval.title, else: "Approval"),
      approval: approval,
      status: approval && Approvals.status(approval),
      now: DateTime.utc_now()
    )
  end

  # Without the errors, that only appear after a try
  defp decision_form(approval, answer \\ %{}),
    do: approval |> Approvals.change_visitor(answer) |> answer_form()

  defp answer_form(changeset), do: to_form(changeset, as: :answer)
end

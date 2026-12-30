defmodule BlackboexWeb.FormLive.Answers do
  @moduledoc "What people answered in a form, and what the flow did with each answer."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.InterfaceCard, only: [interface_status: 1]
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.MiniBars
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Tables.DataGrid
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.FormLive.Helpers

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.FormField

  @page_size 50
  @days 30
  @refresh_ms 10_000

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    base = project_path(socket.assigns.current_scope, "/forms")
    socket = assign(socket, base: base, form: nil)

    {:ok,
     with_form(socket, id, fn form ->
       if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

       assign(socket,
         page_title: "Answers of #{form.title}",
         path: "#{base}/#{form.id}/answers",
         flow_path: project_path(socket.assigns.current_scope, "/flows/#{form.flow.id}/edit"),
         form: form,
         columns: columns(form)
       )
     end)}
  end

  @impl true
  def handle_params(_params, _uri, %{assigns: %{form: nil}} = socket), do: {:noreply, socket}

  def handle_params(params, _uri, socket) do
    {:noreply,
     socket
     |> assign(page: read_page(params["page"]), open_id: params["answer"])
     |> load()}
  end

  @impl true
  def handle_info(:refresh, socket), do: {:noreply, load(socket)}

  @impl true
  def handle_event("close", _params, socket),
    do:
      {:noreply, push_patch(socket, to: page_url(socket.assigns.path, page: socket.assigns.page))}

  @impl true
  def render(%{form: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.page_header title={@form.title} back_path={@base} back_label="All forms">
      <:badge><.interface_status interface={@form} /></:badge>
      <:actions>
        <.link_tabs tabs={tabs(@base, @form, @count.total)} active={:answers} size="sm" />
      </:actions>
    </.page_header>

    <div class={["flex min-h-0 flex-1", scope_class(@form.color)]}>
      <div class="flex min-w-0 flex-1 flex-col">
        <div
          :if={@count.total > 0}
          class="flex items-end justify-between gap-4 border-b bg-card px-5 py-4"
        >
          <div>
            <p class="text-2xl font-semibold leading-none tabular-nums" data-role="total">
              {@count.total}
            </p>
            <p class="mt-1 text-xs text-muted-foreground">
              {Enum.sum(@count.days)} in the last {length(@count.days)} days
            </p>
          </div>
          <.mini_bars
            values={@count.days}
            label={"Answers in each of the last #{length(@count.days)} days"}
            class="h-10 text-primary"
          />
        </div>

        <.empty_state
          :if={@count.total == 0}
          icon="hero-inbox"
          icon_class="text-primary"
          title="No answers yet"
          description={
            if Interfaces.open?(@form),
              do: "Share the link. Each answer appears here by itself.",
              else: "Publish the form first. Then you can share its link."
          }
          class="m-6 flex-1"
        >
          <:actions>
            <.copy_link :if={Interfaces.open?(@form)} url={form_url(@form)} class="w-96 text-left" />
            <.button
              :if={!Interfaces.open?(@form)}
              variant="primary"
              navigate={"#{@base}/#{@form.id}"}
            >
              Go to the form
            </.button>
          </:actions>
        </.empty_state>

        <.data_grid
          :if={@answers != []}
          id="form-answers"
          class="flex-1"
          columns={@columns}
          rows={@rows}
          selected={@open && @open.id}
          row_path={&page_url(@path, page: @page, answer: &1.id)}
        >
          <:lead :let={row} label="When">
            <span class="inline-flex items-center gap-2" title={status(row.status)}>
              <span class={["size-1.5 rounded-full", execution_status_dot(row.status)]} />
              {since(row.time, @now)}
            </span>
          </:lead>
        </.data_grid>
        <.pager page={@page} pages={@pages} path={&page_url(@path, page: &1)} />
      </div>

      <.drawer
        :if={@open}
        title={since(@open.inserted_at, @now)}
        icon="hero-inbox"
        icon_class="bg-primary/15 text-primary"
        on_close="close"
        body_class="space-y-6 p-4"
        data-role="answer-drawer"
      >
        <dl class="space-y-4">
          <div :for={column <- @columns}>
            <dt class="flex items-center gap-1.5 text-xs text-muted-foreground">
              <.type_icon type={column.type} /> {column.label}
            </dt>
            <dd
              class={["mt-1 break-words text-sm", column.type == "long_text" && "whitespace-pre-wrap"]}
              phx-no-format
            ><.cell column={column} value={@values[column.name]} /></dd>
          </div>
        </dl>
        <section class="space-y-3 border-t pt-4">
          <.section_heading>What the flow did</.section_heading>
          <p class="flex items-center gap-2 text-sm" data-role="answer-status">
            <span class={["size-2 rounded-full", execution_status_dot(@open.status)]} />
            {status(@open.status)}
          </p>
          <.data_view :if={@open.status == "completed"} data={@open.output} />
          <.link_tile
            navigate={"#{@flow_path}?execution=#{@open.id}"}
            title="See each step"
            description={@form.flow.name}
          >
            <:media><.icon name="hero-arrow-path" class="size-5 text-accent-violet" /></:media>
          </.link_tile>
        </section>
      </.drawer>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{form: form, page: page, columns: columns}} = socket) do
    count = Interfaces.answer_counts([form], @days)[form.id]
    offset = (page - 1) * @page_size
    answers = Interfaces.list_answers(form, limit: @page_size, offset: offset)
    open = socket.assigns.open_id && Interfaces.get_answer(form, socket.assigns.open_id)

    assign(socket,
      now: DateTime.utc_now(),
      count: count,
      pages: max(ceil(count.total / @page_size), 1),
      answers: answers,
      rows:
        for answer <- answers do
          data = Interfaces.answer_values(columns, answer)
          %{id: answer.id, status: answer.status, time: answer.inserted_at, data: data}
        end,
      open: open,
      values: if(open, do: Interfaces.answer_values(columns, open), else: %{})
    )
  end

  # Who answered is not a field of the form, but it is part of the answer
  defp columns(form) do
    fields = for field <- Interfaces.fields(form), not field.hidden, do: field

    if form.access == "project",
      do: [%FormField{name: "submitted_by", label: "From", type: "email"} | fields],
      else: fields
  end

  defp page_url(path, params) do
    params =
      Enum.reject(params, fn {name, value} -> value == nil or {name, value} == {:page, 1} end)

    if params == [], do: path, else: "#{path}?#{URI.encode_query(params)}"
  end

  defp status("completed"), do: "The flow ended well"
  defp status("failed"), do: "The flow failed"
  defp status("halted"), do: "The flow waits"
  defp status(_running), do: "The flow is running"
end

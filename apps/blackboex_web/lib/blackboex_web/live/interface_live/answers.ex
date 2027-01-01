defmodule BlackboexWeb.InterfaceLive.Answers do
  @moduledoc "What people answered in a form, and what the flow did with each answer."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.InterfaceStatus, only: [interface_status: 1]
  import BlackboexWeb.Components.Interfaces.Uses
  import BlackboexWeb.Components.Shared.ColorSwatches, only: [scope_class: 1]
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Drawer
  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Pager
  import BlackboexWeb.Components.Shared.ThingHeader
  import BlackboexWeb.Components.Tables.DataGrid
  import BlackboexWeb.Components.Tables.TableFormat
  import BlackboexWeb.Components.TimeFormat
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.InterfaceLive.Helpers

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.FormField

  @page_size 50
  @days 30
  @refresh_ms 10_000

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    socket = socket |> assign_kind() |> assign(form: nil)

    {:ok,
     with_interface(socket, id, fn form ->
       if connected?(socket), do: :timer.send_interval(@refresh_ms, :refresh)

       assign(socket,
         page_title: "Answers of #{form.title}",
         path: "#{socket.assigns.base}/#{form.id}/answers",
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
      {:noreply,
       push_patch(socket, to: with_params(socket.assigns.path, page: socket.assigns.page))}

  @impl true
  def render(%{form: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.thing_header kind={:forms} thing={@form} scope={@current_scope}>
      <:badge><.interface_status interface={@form} /></:badge>
      <:actions>
        <.link_tabs tabs={tabs(@base, @form, @count.total)} active={:uses} size="sm" />
      </:actions>
    </.thing_header>

    <div class={["flex min-h-0 flex-1", scope_class(@form.color)]}>
      <div class="flex min-w-0 flex-1 flex-col">
        <.use_stats :if={@count.total > 0} count={@count} unit="Answers" />
        <.no_uses
          :if={@count.total == 0}
          interface={@form}
          title="No answers yet"
          icon={@about.uses_icon}
          url={public_url(@form)}
          path={"#{@base}/#{@form.id}"}
        />

        <.data_grid
          :if={@answers != []}
          id="form-answers"
          class="flex-1"
          columns={@columns}
          rows={@rows}
          selected={@open && @open.id}
          row_path={&with_params(@path, page: @page, answer: &1.id)}
        >
          <:lead :let={row} label="When">
            <span class="inline-flex items-center gap-2">
              <.flow_status status={row.status} label={false} /> {since(row.time, @now)}
            </span>
          </:lead>
        </.data_grid>
        <.pager page={@page} pages={@pages} path={&with_params(@path, page: &1)} />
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
          <.flow_status status={@open.status} class="text-sm" data-role="answer-status" />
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
    count = Interfaces.use_counts([form], @days)[form.id]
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
end

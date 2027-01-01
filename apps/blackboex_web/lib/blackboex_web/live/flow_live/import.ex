defmodule BlackboexWeb.FlowLive.Import do
  @moduledoc """
  Brings a flow from a file that `BlackboexWeb.FlowLive.Copy` made. Shows what will be created,
  what changes and what is missing, and only then does it.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.FlowEditor.TransferPlan
  import BlackboexWeb.Components.Shared.FileDrop
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.HowTo
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.FlowLive.Transfers, only: [blocked?: 1, nothing_to_do?: 1]

  alias Blackboex.Flows
  alias BlackboexWeb.FileUploads
  alias BlackboexWeb.FlowLive.Transfers
  alias BlackboexWeb.UploadToMemory

  @max_file 10_000_000

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(
       page_title: "Import a flow",
       base: project_path(socket.assigns.current_scope, ""),
       file: nil
     )
     |> Transfers.clear()
     |> allow_upload(:package,
       accept: ~w(.json),
       max_entries: 1,
       max_file_size: @max_file,
       auto_upload: true,
       progress: &read/3,
       writer: &UploadToMemory.writer/3
     )}
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("choose_file", _params, socket), do: {:noreply, assign(socket, error: nil)}

  def handle_event("cancel_file", params, socket),
    do: {:noreply, FileUploads.cancel(socket, params)}

  def handle_event("another", _params, socket),
    do: {:noreply, socket |> assign(file: nil) |> Transfers.clear()}

  def handle_event("import", _params, %{assigns: %{plan: %{}}} = socket),
    do: {:noreply, Transfers.run(socket, socket.assigns.file)}

  defp read(:package, %{done?: false}, socket), do: {:noreply, socket}

  defp read(:package, entry, socket) do
    content = consume_uploaded_entry(socket, entry, fn %{content: content} -> {:ok, content} end)

    case Flows.decode_package(content) do
      {:ok, package} ->
        {:noreply,
         socket
         |> assign(file: entry.client_name)
         |> Transfers.put_plan(package, socket.assigns.current_scope.project)}

      {:error, message} ->
        {:noreply, assign(socket, error: message)}
    end
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title="Import a flow"
      back_path={"#{@base}/flows/new"}
      back_label="Other ways to start"
    />
    <.page>
      <div class="mx-auto max-w-3xl space-y-6">
        <%= if @plan do %>
          <.transfer_route
            title={title(@plan.package)}
            from={@file}
            from_icon="hero-document-text"
            to={@plan.project.name}
          />
          <.outcome
            :if={@done}
            tone="success"
            icon="hero-check-circle"
            title="It is here"
            data-role="transfer-done"
          >
            <p>New flows arrive as drafts: look at them and activate them when they are ready.</p>
            <:actions>
              <.button variant="primary" size="sm" navigate={"#{@base}/flows/#{@done.id}/edit"}>
                Open {@done.name}
              </.button>
              <.button variant="outline" size="sm" phx-click="another">Import another file</.button>
            </:actions>
          </.outcome>
          <.transfer_plan plan={@plan} base={@base} />
          <.hint :if={@error} tone="error">{@error}</.hint>
          <div :if={!@done} class="flex items-center gap-3">
            <.hint class="flex-1" icon="hero-hand-raised-mini">
              <%= if nothing_to_do?(@plan) do %>
                This project already has all of it, the same as in the file.
              <% else %>
                Nothing of this project is deleted. A flow that changes keeps its earlier versions.
              <% end %>
            </.hint>
            <.button variant="outline" phx-click="another">Another file</.button>
            <.button
              variant="primary"
              phx-click="import"
              phx-disable-with="Importing..."
              disabled={blocked?(@plan) or nothing_to_do?(@plan)}
              data-testid="flow-import"
            >
              <.icon name="hero-arrow-up-tray" class="mr-1.5 size-4" /> Import
            </.button>
          </div>
        <% else %>
          <.panel>
            <form id="import-form" phx-change="choose_file" phx-submit="choose_file">
              <.file_drop upload={@uploads.package} hint="The JSON file of a flow, up to 10 MB" />
              <.hint :if={@error} tone="error" class="mt-3">{@error}</.hint>
            </form>
          </.panel>
          <div class="grid gap-4 sm:grid-cols-3">
            <.how_to icon="hero-arrow-down-tray" color="accent-violet" title="Get the file">
              Open a flow in any Blackboex, choose Copy and then To a file.
            </.how_to>
            <.how_to icon="hero-eye" color="accent-sky" title="See it first">
              What is new here, what changes and what is missing. Nothing happens before you import.
            </.how_to>
            <.how_to icon="hero-code-bracket" color="accent-amber" title="Trust who sent it">
              A flow has code that runs here after you activate it. Read the steps of a file from
              someone else.
            </.how_to>
          </div>
        <% end %>
      </div>
    </.page>
    """
  end

  defp title(package), do: Enum.find(package.flows, &(&1.slug == package.main)).name
end

defmodule BlackboexWeb.FlowLive.Copy do
  @moduledoc """
  Makes a copy of a flow: in its project, in another one, or in a file. To send it again to a
  project updates the copy that is there, after showing what changes.

  The choice is in the URL: `to` is `here`, `project` or `file`, and `project` is where it goes.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.FlowEditor.TransferPlan
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.HowTo
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.FlowLive.Transfers, only: [blocked?: 1, nothing_to_do?: 1]

  alias Blackboex.Flows
  alias BlackboexWeb.FlowLive.Transfers

  @places %{"here" => :here, "project" => :project, "file" => :file}

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    base = project_path(scope, "/flows")

    with {:ok, id} <- Ecto.UUID.cast(id),
         %{} = flow <- Flows.get_project_flow(scope.project.id, id) do
      {:ok,
       socket
       |> assign(
         page_title: "Copy #{flow.name}",
         flow: flow,
         package: Flows.pack(flow),
         base: base,
         path: "#{base}/#{flow.id}/copy",
         destinations: Transfers.destinations(scope),
         search: "",
         to: :here,
         there: nil,
         name_error: nil
       )
       |> Transfers.clear()}
    else
      _missing ->
        {:ok, socket |> put_flash(:error, "Flow not found.") |> push_navigate(to: base)}
    end
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{flow: _flow}} = socket) do
    socket = socket |> assign(to: @places[params["to"]] || :here, there: nil) |> Transfers.clear()
    {:noreply, choose_project(socket, params["project"])}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("choose", %{"value" => to}, socket) when is_map_key(@places, to),
    do: {:noreply, push_patch(socket, to: "#{socket.assigns.path}?to=#{to}")}

  def handle_event("search", %{"search" => search}, socket),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("pick", %{"id" => id}, socket) do
    query = URI.encode_query(%{to: "project", project: id})
    {:noreply, push_patch(socket, to: "#{socket.assigns.path}?#{query}")}
  end

  def handle_event("change", _params, socket),
    do: {:noreply, push_patch(socket, to: "#{socket.assigns.path}?to=project")}

  def handle_event("duplicate", %{"name" => name}, socket) do
    %{flow: flow, base: base, current_scope: scope} = socket.assigns

    case Flows.duplicate_flow(flow, String.trim(name), scope.user.id) do
      {:ok, copy} ->
        {:noreply,
         socket
         |> put_flash(:info, "This is the copy. It is a draft.")
         |> push_navigate(to: "#{base}/#{copy.id}/edit")}

      {:error, changeset} ->
        {:noreply, assign(socket, name_error: format_changeset_errors(changeset))}
    end
  end

  def handle_event("send", _params, %{assigns: %{plan: %{project: there}}} = socket) do
    scope = socket.assigns.current_scope

    case Transfers.destination(scope, there.id) do
      {:ok, _project} -> {:noreply, Transfers.run(socket, scope.project.name)}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Not authorized.")}
    end
  end

  def handle_event("download", _params, socket) do
    %{flow: flow, package: package} = socket.assigns
    file = %{content: Flows.encode_package(package), filename: "#{flow.slug}.json"}
    {:noreply, push_event(socket, "download_file", file)}
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title={"Copy #{@flow.name}"}
      back_path={"#{@base}/#{@flow.id}/edit"}
      back_label="Back to the flow"
    />
    <.page>
      <div class="mx-auto max-w-3xl space-y-6">
        <.choice_tiles
          options={[
            {"here", "In this project", "hero-document-duplicate"},
            {"project", "To another project", "hero-paper-airplane"},
            {"file", "To a file", "hero-arrow-down-tray"}
          ]}
          selected={to_string(@to)}
          event="choose"
          field="to"
          label="Where the copy goes"
          cols="3"
        />
        <.here :if={@to == :here} flow={@flow} error={@name_error} />
        <.to_project :if={@to == :project} {assigns} />
        <.to_file :if={@to == :file} {assigns} />
      </div>
    </.page>
    """
  end

  attr :flow, :map, required: true
  attr :error, :string, required: true

  defp here(assigns) do
    ~H"""
    <.panel class="space-y-5">
      <form id="duplicate-form" phx-submit="duplicate" class="flex items-end gap-3">
        <div class="min-w-0 flex-1">
          <.input
            name="name"
            id="copy-name"
            value={"#{@flow.name} (copy)"}
            label="Name of the copy"
            maxlength="200"
            required
          />
        </div>
        <.button type="submit" variant="primary" class="mb-2" data-testid="flow-duplicate">
          <.icon name="hero-document-duplicate" class="mr-1.5 size-4" /> Make a copy
        </.button>
      </form>
      <.hint :if={@error} tone="error">{@error}</.hint>
      <div class="grid gap-4 border-t pt-5 sm:grid-cols-2">
        <.how_to icon="hero-arrow-path" color="accent-violet" title="The same steps">
          The copy starts as a draft, so it does not run until you activate it. It has its own address
          and secret.
        </.how_to>
        <.how_to icon="hero-link" color="accent-teal" title="Shares the rest">
          Both use the same tables, documents, APIs and sub-flows. Schedules, forms and chats stay
          with the first one.
        </.how_to>
      </div>
    </.panel>
    """
  end

  defp to_project(%{destinations: []} = assigns) do
    ~H"""
    <.empty_state
      icon="hero-folder-plus"
      icon_class="text-accent-emerald"
      title="There is no other project to send it to"
      description="Create one, such as Production, or ask to be an editor of one that exists."
    />
    """
  end

  defp to_project(assigns) do
    ~H"""
    <%= if @plan do %>
      <.transfer_route title={@flow.name} from={@current_scope.project.name} to={@there.name} />
      <.outcome
        :if={@done}
        tone="success"
        icon="hero-check-circle"
        title={"#{@there.name} has it"}
        data-role="transfer-done"
      >
        <p>
          New flows arrive as drafts. The ones that were active are already running their new version.
        </p>
        <:actions>
          <.button
            variant="primary"
            size="sm"
            navigate={"#{@there_path}/flows/#{@done.id}/edit"}
          >
            Open it in {@there.name}
          </.button>
          <.button variant="outline" size="sm" phx-click="change">Another project</.button>
        </:actions>
      </.outcome>
      <.transfer_plan plan={@plan} base={@there_path} />
      <.hint :if={@error} tone="error">{@error}</.hint>
      <div :if={!@done} class="flex items-center gap-3">
        <.hint class="flex-1" icon="hero-hand-raised-mini">
          <%= if nothing_to_do?(@plan) do %>
            {@there.name} already has all of it, the same as here.
          <% else %>
            Rows, documents, secrets, schedules, forms, chats and limits stay here. Nothing of {@there.name} is deleted.
          <% end %>
        </.hint>
        <.button variant="outline" phx-click="change">Another project</.button>
        <.button
          variant="primary"
          phx-click="send"
          phx-disable-with="Sending..."
          disabled={blocked?(@plan) or nothing_to_do?(@plan)}
          data-testid="flow-send"
        >
          <.icon name="hero-paper-airplane" class="mr-1.5 size-4" /> Send to {@there.name}
        </.button>
      </div>
    <% else %>
      <.panel>
        <.item_picker
          id="project-picker"
          items={@destinations}
          search={@search}
          placeholder="Search projects"
          icon="hero-folder-open"
          color="accent-emerald"
        />
      </.panel>
      <div class="grid gap-4 sm:grid-cols-2">
        <.how_to icon="hero-eye" color="accent-sky" title="You see it first">
          The list of what is new there, what changes and what is missing. Nothing happens before you
          send it.
        </.how_to>
        <.how_to
          icon="hero-arrow-path-rounded-square"
          color="accent-amber"
          title="Send it again later"
        >
          Change the flow here and send it once more. The one that is there gets a new version.
        </.how_to>
      </div>
    <% end %>
    """
  end

  defp to_file(assigns) do
    ~H"""
    <.transfer_route
      title={@flow.name}
      from={@current_scope.project.name}
      to={"#{@flow.slug}.json"}
      to_icon="hero-document-text"
    />
    <.package_contents package={@package} />
    <.outcome tone="default" icon="hero-lock-closed" title="Secrets stay here">
      <p>
        The file has the names of the environment variables, and never their values. A token written
        in the authentication, a header or the address of an HTTP step becomes a variable too.
      </p>
      <p>
        Something secret that you typed inside your own code or in the body of a request goes with it,
        when it is not the value of a variable. Look there before you share the file.
      </p>
    </.outcome>
    <div class="flex items-center gap-4">
      <.hint class="flex-1">
        In another installation or project, choose <strong>Import</strong> in the list of flows.
      </.hint>
      <.button variant="primary" phx-click="download" data-testid="flow-export">
        <.icon name="hero-arrow-down-tray" class="mr-1.5 size-4" /> Download the file
      </.button>
    </div>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp choose_project(%{assigns: %{to: :project}} = socket, id) when is_binary(id) do
    %{destinations: destinations, package: package} = socket.assigns

    case Enum.find(destinations, &(&1.id == id)) do
      nil ->
        socket

      project ->
        path = project_path(%{socket.assigns.current_scope | project: project}, "")
        socket |> assign(there: project, there_path: path) |> Transfers.put_plan(package, project)
    end
  end

  defp choose_project(socket, _id), do: socket
end

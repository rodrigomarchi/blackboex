defmodule BlackboexWeb.FlowLive.Index do
  @moduledoc """
  LiveView listing Flows of a project.
  Includes inline modal for creating new flows.
  """

  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.FlowLive.IndexHelpers}

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.FlowLive.Components.CreateFlowModal

  alias Blackboex.Flows
  alias Blackboex.Flows.Templates
  alias Blackboex.Policy
  alias BlackboexWeb.Components.SidebarTreeComponent
  alias BlackboexWeb.FlowLive.IndexHelpers

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    flows = list_scoped_flows(scope, "")

    {:ok,
     assign(socket,
       flows: flows,
       search: "",
       page_title: "Flows",
       show_create_modal: false,
       create_mode: :template,
       selected_template: nil,
       template_categories: Templates.list_by_category(),
       active_category: IndexHelpers.get_first_category(),
       create_form: to_form(%{"name" => "", "description" => ""}),
       create_error: nil
     )}
  end

  # ── Search ───────────────────────────────────────────────────────────────

  @impl true
  def handle_event("search", %{"search" => query}, socket) do
    query = String.slice(query, 0, 200)
    flows = list_scoped_flows(socket.assigns.current_scope, query)

    {:noreply, assign(socket, flows: flows, search: query)}
  end

  # ── Delete ───────────────────────────────────────────────────────────────

  @impl true
  def handle_event("delete", %{"id" => id}, socket) do
    scope = socket.assigns.current_scope
    org = scope.organization

    with :ok <- Policy.authorize_and_track(:flow_delete, scope, org),
         flow when not is_nil(flow) <- Flows.get_project_flow(scope.project.id, id) do
      case Flows.delete_flow(flow) do
        {:ok, _flow} ->
          flows = list_scoped_flows(scope, socket.assigns.search)

          {:noreply,
           socket
           |> assign(flows: flows)
           |> SidebarTreeComponent.refresh()
           |> put_flash(:info, "Flow deleted.")}

        {:error, _changeset} ->
          {:noreply, put_flash(socket, :error, "Could not delete flow.")}
      end
    else
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Not authorized.")}
      nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
    end
  end

  # ── Create Modal ─────────────────────────────────────────────────────────

  @impl true
  def handle_event("open_create_modal", _params, socket) do
    {:noreply,
     assign(socket,
       show_create_modal: true,
       create_mode: :template,
       selected_template: nil,
       active_category: IndexHelpers.get_first_category(),
       create_form: to_form(%{"name" => "", "description" => ""}),
       create_error: nil
     )}
  end

  @impl true
  def handle_event("close_create_modal", _params, socket) do
    {:noreply, assign(socket, show_create_modal: false)}
  end

  @impl true
  def handle_event("set_create_mode", %{"mode" => "blank"}, socket) do
    {:noreply, assign(socket, create_mode: :blank, selected_template: nil, create_error: nil)}
  end

  def handle_event("set_create_mode", %{"mode" => "template"}, socket) do
    {:noreply, assign(socket, create_mode: :template, create_error: nil)}
  end

  @impl true
  def handle_event("set_active_category", %{"category" => cat}, socket) do
    {:noreply, assign(socket, active_category: cat, selected_template: nil)}
  end

  @impl true
  def handle_event("select_template", %{"id" => template_id}, socket) do
    template = Templates.get(template_id)

    {:noreply,
     assign(socket,
       selected_template: template,
       create_form: to_form(%{"name" => template.name, "description" => template.description})
     )}
  end

  @impl true
  def handle_event("create_flow", %{"name" => name, "description" => description}, socket) do
    name = String.trim(name)
    description = String.trim(description)

    if name == "" do
      {:noreply, assign(socket, create_error: "Name is required")}
    else
      do_create_flow(socket, name, description)
    end
  end

  defp do_create_flow(socket, name, description) do
    scope = socket.assigns.current_scope
    org = scope.organization
    user = scope.user

    with :ok <- Policy.authorize_and_track(:flow_create, scope, org) do
      attrs = %{
        name: name,
        description: if(description != "", do: description, else: nil),
        organization_id: org.id,
        project_id: scope.project.id,
        user_id: user.id
      }

      result =
        case socket.assigns.selected_template do
          nil -> Flows.create_flow(attrs)
          template -> Flows.create_flow_from_template(attrs, template.id)
        end

      case result do
        {:ok, flow} ->
          {:noreply,
           redirect(socket,
             to: flow_edit_path(socket.assigns.current_scope, flow)
           )}

        # What the template needs does not fit in the project
        {:error, message} when is_binary(message) ->
          {:noreply, assign(socket, create_error: message)}

        {:error, changeset} ->
          {:noreply, assign(socket, create_error: format_changeset_errors(changeset))}
      end
    else
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "Not authorized.")}
    end
  end

  # ── Render ───────────────────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-arrow-path" icon_class="text-accent-violet" title="Flows">
      <:actions>
        <.button
          variant="outline"
          navigate={project_path(@current_scope, "/flows/import")}
          data-testid="flow-index-import"
        >
          <.icon name="hero-arrow-up-tray" class="mr-2 size-4 text-accent-sky" /> Import
        </.button>
        <.button variant="primary" phx-click="open_create_modal" data-testid="flow-index-create">
          <.icon name="hero-plus" class="mr-2 size-4 text-accent-emerald" /> Create Flow
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.form :let={_f} for={%{}} as={:search} id="flow-search-form" phx-change="search" class="w-full">
        <.input
          type="text"
          name="search"
          value={@search}
          placeholder="Search flows by name or description..."
          phx-debounce="300"
        />
      </.form>

      <%= if @flows == [] do %>
        <.empty_state
          icon="hero-arrow-path"
          title="No flows found"
          description={
            if @search != "",
              do: "No flows match your search. Try a different query.",
              else: "Get started by creating your first visual workflow."
          }
        >
          <:actions :if={@search == ""}>
            <.button variant="primary" phx-click="open_create_modal" data-testid="flow-empty-create">
              Create Flow
            </.button>
          </:actions>
        </.empty_state>
      <% else %>
        <.table id="flows" rows={@flows}>
          <:col :let={flow} label="Flow">
            <div class="flex items-center gap-3">
              <.icon_badge icon="hero-arrow-path" color="accent-violet" />
              <div class="min-w-0">
                <.link
                  navigate={flow_edit_path(@current_scope, flow)}
                  class="font-medium text-sm hover:underline truncate block"
                >
                  {flow.name}
                </.link>
                <p :if={flow.description} class="text-muted-caption truncate max-w-xs">
                  {flow.description}
                </p>
              </div>
            </div>
          </:col>
          <:col :let={flow} label="Status">
            <.badge class={IndexHelpers.flow_status_classes(flow.status)}>{flow.status}</.badge>
          </:col>
          <:col :let={flow} label="Created">
            <span class="text-muted-caption">
              {Calendar.strftime(flow.inserted_at, "%b %d, %Y")}
            </span>
          </:col>
          <:action :let={flow}>
            <div class="flex items-center gap-4">
              <.link
                navigate={flow_edit_path(@current_scope, flow)}
                class="inline-flex items-center link-primary"
              >
                <.icon name="hero-pencil-square-mini" class="mr-1 size-3" /> Edit
              </.link>
              <.link
                navigate={project_path(@current_scope, "/flows/#{flow.id}/copy")}
                class="inline-flex items-center link-primary"
              >
                <.icon name="hero-document-duplicate-mini" class="mr-1 size-3" /> Copy
              </.link>
              <.button
                phx-click="request_confirm"
                phx-value-action="delete"
                phx-value-id={flow.id}
                variant="link"
                size="sm"
                class="link-destructive"
              >
                <.icon name="hero-trash-mini" class="mr-1 size-3" /> Delete
              </.button>
            </div>
          </:action>
        </.table>
      <% end %>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm[:variant] || :warning}
        confirm_label={@confirm[:confirm_label] || "Confirm"}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />

      <.create_flow_modal
        show={@show_create_modal}
        create_mode={@create_mode}
        selected_template={@selected_template}
        template_categories={@template_categories}
        active_category={@active_category}
        create_form={@create_form}
        create_error={@create_error}
      />
    </.page>
    """
  end

  defp flow_edit_path(scope, flow), do: project_path(scope, "/flows/#{flow.id}/edit")

  defp list_scoped_flows(%{project: project}, search) do
    project.id
    |> Flows.list_for_project()
    |> filter_flows(search)
  end

  defp filter_flows(flows, ""), do: flows
  defp filter_flows(flows, nil), do: flows

  defp filter_flows(flows, search) do
    term = String.downcase(search)
    Enum.filter(flows, &flow_matches?(&1, term))
  end

  defp flow_matches?(flow, term) do
    [flow.name, flow.description]
    |> Enum.reject(&is_nil/1)
    |> Enum.any?(fn value ->
      value
      |> to_string()
      |> String.downcase()
      |> String.contains?(term)
    end)
  end
end

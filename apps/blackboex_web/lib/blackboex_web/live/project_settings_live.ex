defmodule BlackboexWeb.ProjectSettingsLive do
  @moduledoc """
  Project settings.
  Tabbed layout: Dashboard (default), General, Members, API Keys, Env Vars, LLM Integrations.
  Dashboard tab embeds the full metrics dashboard with sub-navigation.
  """

  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.Components.Shared.DashboardNav
  import BlackboexWeb.Components.Shared.ProjectSettingsTabs
  import BlackboexWeb.DashboardLive.Content

  alias Blackboex.Projects
  alias BlackboexWeb.DashboardLive.Loader

  @dashboard_actions [:dashboard, :apis, :flows, :llm]

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    project = scope.project
    org = scope.organization
    changeset = if project, do: Projects.Project.changeset(project, %{}), else: nil

    {:ok,
     socket
     |> assign(:org, org)
     |> assign(:project, project)
     |> assign(:form, changeset && to_form(changeset))
     |> Loader.init()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, load_content(socket, socket.assigns.live_action, params)}
  end

  defp load_content(socket, action, params) when action in @dashboard_actions,
    do: Loader.load(socket, action, params)

  defp load_content(socket, :general, _params) do
    project = socket.assigns.project
    assign(socket, :page_title, "#{(project && project.name) || "Project"} Settings")
  end

  @impl true
  def handle_event("validate", %{"project" => params}, socket) do
    changeset =
      socket.assigns.project
      |> Projects.Project.changeset(params)
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :form, to_form(changeset))}
  end

  @impl true
  def handle_event("save", %{"project" => params}, socket) do
    case Projects.update_project(socket.assigns.project, params) do
      {:ok, project} ->
        changeset = Projects.Project.changeset(project, %{})

        {:noreply,
         socket
         |> assign(:project, project)
         |> assign(:form, to_form(changeset))
         |> put_flash(:info, "Project updated successfully")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-cog-6-tooth" icon_class="text-accent-blue" title="Project Settings" />
    <.page>
      <.project_settings_tabs
        :if={@project && @org}
        active={tab_active(@live_action)}
        org_slug={@org.slug}
        project_slug={@project.slug}
      />

      <%= if @live_action in [:dashboard, :apis, :flows, :llm] do %>
        <.dashboard_nav active={nav_key(@live_action)} base_path={@base_path} />
        <%= if @live_action == :dashboard do %>
          <.overview_content summary={@summary} />
        <% end %>
        <%= if @live_action == :apis do %>
          <.apis_content metrics={@metrics} period={@period} base_path={@base_path} />
        <% end %>
        <%= if @live_action == :flows do %>
          <.flows_content metrics={@metrics} period={@period} base_path={@base_path} />
        <% end %>
        <%= if @live_action == :llm do %>
          <.llm_content metrics={@metrics} series={@series} period={@period} base_path={@base_path} />
        <% end %>
      <% end %>

      <%= if @live_action == :general do %>
        <div class="max-w-lg space-y-4">
          <.section_heading>General</.section_heading>

          <.form
            :let={f}
            for={@form}
            id="project-settings-form"
            phx-change="validate"
            phx-submit="save"
            class="space-y-4"
          >
            <.input field={f[:name]} type="text" label="Project Name" required />
            <.input field={f[:description]} type="textarea" label="Description" />
            <.input field={f[:slug]} type="text" label="Slug" disabled />
            <.form_actions spacing="tight">
              <.button type="submit" variant="primary">Save Changes</.button>
            </.form_actions>
          </.form>
        </div>
      <% end %>
    </.page>
    """
  end

  defp tab_active(action) when action in [:dashboard, :apis, :flows, :llm], do: :dashboard
  defp tab_active(:general), do: :general

  defp nav_key(:dashboard), do: :overview
  defp nav_key(action), do: action
end

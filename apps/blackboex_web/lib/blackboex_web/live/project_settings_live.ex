defmodule BlackboexWeb.ProjectSettingsLive do
  @moduledoc """
  Project settings.
  Tabbed layout: Dashboard (default), General, Members, API Keys, Env Vars, LLM Integrations.
  Dashboard tab embeds the full metrics dashboard with sub-navigation.
  """

  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.ProjectSettingsTabs
  import BlackboexWeb.Components.Shared.StatChip
  import BlackboexWeb.DashboardLive.Content, only: [dashboard: 1]

  alias Blackboex.Flows
  alias Blackboex.History
  alias Blackboex.Policy
  alias Blackboex.Projects
  alias Blackboex.Projects.Project
  alias BlackboexWeb.DashboardLive.Loader

  @dashboard_actions [:dashboard, :apis, :flows, :spending]

  @history_choices [
    {"30", "30 days", "hero-clock"},
    {"90", "90 days", "hero-calendar-days"},
    {"180", "180 days", "hero-calendar"},
    {"365", "1 year", "hero-archive-box"},
    {"", "Everything", "hero-circle-stack"}
  ]

  @history_kinds [
    {:flow_executions, "Runs of flows", "hero-arrow-path", "text-accent-violet"},
    {:invocation_logs, "Calls of APIs", "hero-bolt", "text-accent-amber"},
    {:test_requests, "Test requests", "hero-beaker", "text-accent-teal"},
    {:agent_runs, "Runs of the AI agents", "hero-sparkles", "text-accent-sky"},
    {:quality_runs, "Runs of quality tests", "hero-check-badge", "text-accent-violet"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    %{project: project, organization: org} = scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(org: org, project: project, usage: %{}, older: 0, editing: nil)
     |> assign(:can_limit?, Policy.authorize?(:project_update, scope, org))
     |> assign(history_choices: @history_choices, history_kinds: @history_kinds)
     |> assign_form(%{})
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
    assign(socket, page_title: "#{project.name} Settings", usage: History.usage(project.id))
  end

  @impl true
  def handle_event("validate", %{"project" => params}, socket),
    do: {:noreply, assign_form(socket, read(params))}

  # The rest of the form may have changes that are not saved yet
  @impl true
  def handle_event("choose", %{"field" => "history_days", "value" => days}, socket) do
    params = read(Map.put(socket.assigns.form.params, "history_days", days))
    {:noreply, socket |> assign_form(params) |> count_older()}
  end

  @impl true
  def handle_event("save", %{"project" => params}, socket) do
    case Projects.update_project(socket.assigns.project, read(params)) do
      {:ok, project} ->
        {:noreply,
         socket
         |> assign(project: project, older: 0)
         |> assign_form(%{})
         |> put_flash(:info, "Project updated successfully")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  # ── Limits of AI spending ────────────────────────────────────

  @impl true
  def handle_event("edit_limit", params, socket) do
    case limited(socket.assigns.project, params) do
      nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
      owner -> {:noreply, assign(socket, :editing, editing(owner))}
    end
  end

  @impl true
  def handle_event("close_limit", _params, socket),
    do: {:noreply, assign(socket, :editing, nil)}

  @impl true
  def handle_event(
        "save_limit",
        %{"limit" => dollars},
        %{assigns: %{editing: %{owner: owner} = editing}} = socket
      ) do
    case set_limit(owner, dollars) do
      {:ok, saved} ->
        project = if is_struct(saved, Project), do: saved, else: socket.assigns.project

        {:noreply,
         socket
         |> assign(editing: nil, project: project)
         |> Loader.load(:spending, %{"project_slug" => project.slug})
         |> put_flash(:info, "Limit saved.")}

      {:error, changeset} ->
        [{_field, {message, _options}} | _rest] = changeset.errors
        editing = %{editing | value: dollars, error: "It #{message}."}
        {:noreply, assign(socket, :editing, editing)}
    end
  end

  defp limited(project, %{"scope" => "project"}), do: project

  defp limited(project, %{"scope" => "flow", "id" => id}),
    do: Flows.get_project_flow(project.id, id)

  defp editing(owner) do
    %{
      owner: owner,
      name: owner.name,
      scope: if(is_struct(owner, Project), do: :project, else: :flow),
      saved: owner.ai_limit_micros != nil,
      value: owner.ai_limit_micros,
      error: nil
    }
  end

  defp set_limit(%Project{} = project, dollars),
    do: Projects.update_project(project, %{ai_limit_micros: dollars})

  defp set_limit(flow, dollars), do: Flows.set_ai_limit(flow, dollars)

  # Everything comes as an empty text, and Ecto reads one as the default of the field
  defp read(%{"history_days" => ""} = params), do: %{params | "history_days" => nil}
  defp read(params), do: params

  defp assign_form(socket, params) do
    changeset = Project.update_changeset(socket.assigns.project, params)
    action = if params != %{}, do: :validate
    assign(socket, :form, to_form(changeset, action: action))
  end

  # What a shorter time deletes, to say it before the person saves
  defp count_older(%{assigns: %{project: project, form: form}} = socket) do
    days = Ecto.Changeset.get_field(form.source, :history_days)
    older = if days == project.history_days, do: 0, else: History.count_older(project.id, days)
    assign(socket, :older, older)
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-cog-6-tooth" icon_class="text-accent-blue" title="Project Settings" />
    <.page>
      <.project_settings_tabs
        active={tab_active(@live_action)}
        org_slug={@org.slug}
        project_slug={@project.slug}
      />

      <.dashboard
        :if={@live_action != :general}
        tab={@live_action}
        base_path={@base_path}
        period={@period}
        summary={@summary}
        metrics={@metrics}
        org_path={org_path(@current_scope)}
        project={@project}
        editing={@editing}
        can_limit?={@can_limit?}
      />

      <.form
        :let={f}
        :if={@live_action == :general}
        for={@form}
        id="project-settings-form"
        phx-change="validate"
        phx-submit="save"
        class="max-w-3xl space-y-4"
      >
        <.panel variant="divided" padding="none">
          <.form_section title="General" icon="hero-folder" icon_class="text-accent-blue">
            <div class="space-y-4">
              <.input field={f[:name]} type="text" label="Project Name" required />
              <.input field={f[:description]} type="textarea" label="Description" />
              <.input field={f[:slug]} type="text" label="Slug" disabled />
            </div>
          </.form_section>

          <.form_section title="History" icon="hero-clock" icon_class="text-accent-sky">
            <div class="space-y-4">
              <.form_choice label="For how long to keep what already ended">
                <input type="hidden" name={f[:history_days].name} value={f[:history_days].value} />
                <.choice_tiles
                  options={@history_choices}
                  selected={to_string(f[:history_days].value)}
                  event="choose"
                  field="history_days"
                  label="For how long to keep the history"
                  cols="5"
                />
              </.form_choice>

              <.hint :if={@older > 0} tone="warning" data-role="history-warning">
                {older_text(@older)} When you save, it is deleted in the next hour, and there is no
                way back.
              </.hint>

              <.form_choice label="What the project has now">
                <div class="flex flex-wrap gap-2" data-role="history-usage">
                  <.stat_chip
                    :for={{kind, label, icon, icon_class} <- @history_kinds}
                    icon={icon}
                    icon_class={icon_class}
                    label={label}
                    value={@usage[kind]}
                  />
                </div>
              </.form_choice>

              <.hint icon="hero-chat-bubble-left-right-mini">
                The answers of forms and the conversations of chats are runs of a flow, so they go
                too. To keep them, save them in a <.link
                  navigate={project_path(@current_scope, "/tables")}
                  class="font-medium text-foreground underline underline-offset-2"
                >table</.link>.
              </.hint>
              <.hint icon="hero-hand-raised-mini">
                What still runs, or waits for a person or an event, is never deleted.
              </.hint>
            </div>
          </.form_section>
        </.panel>

        <.form_actions spacing="tight">
          <.button type="submit" variant="primary">Save Changes</.button>
        </.form_actions>
      </.form>
    </.page>
    """
  end

  defp older_text(1), do: "1 item is older than that."
  defp older_text(count), do: "#{count} items are older than that."

  defp tab_active(action) when action in @dashboard_actions, do: :dashboard
  defp tab_active(:general), do: :general
end

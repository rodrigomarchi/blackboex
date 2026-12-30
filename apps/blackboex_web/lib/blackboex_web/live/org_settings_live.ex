defmodule BlackboexWeb.OrgSettingsLive do
  @moduledoc """
  Organization settings.
  Tabbed layout: Dashboard (default), General, Members, Activity.
  Dashboard tab embeds the full metrics dashboard with sub-navigation.
  """

  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.DashboardLive.Content, only: [dashboard: 1]

  alias Blackboex.Organizations
  alias Blackboex.Policy
  alias BlackboexWeb.DashboardLive.Loader

  @dashboard_actions [:dashboard, :apis, :flows, :spending]

  @activity_choices [
    {"90", "90 days", "hero-calendar-days"},
    {"180", "180 days", "hero-calendar"},
    {"365", "1 year", "hero-archive-box"},
    {"", "Everything", "hero-circle-stack"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    org = socket.assigns.current_scope.organization
    changeset = if org, do: Organizations.Organization.changeset(org, %{}), else: nil

    {:ok,
     socket
     |> assign(org: org, activity_choices: @activity_choices)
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
    org = socket.assigns.org
    assign(socket, :page_title, "#{(org && org.name) || "Org"} Settings")
  end

  @impl true
  def handle_event("validate", %{"organization" => params}, socket) do
    changeset =
      socket.assigns.org
      |> Organizations.Organization.changeset(read(params))
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :form, to_form(changeset))}
  end

  # The rest of the form may have changes that are not saved yet
  def handle_event("choose", %{"field" => "activity_days", "value" => days}, socket) do
    params = Map.put(socket.assigns.form.params, "activity_days", days)
    handle_event("validate", %{"organization" => params}, socket)
  end

  @impl true
  def handle_event("save", %{"organization" => params}, socket) do
    case Organizations.update_organization(socket.assigns.org, read(params)) do
      {:ok, org} ->
        changeset = Organizations.Organization.changeset(org, %{})

        {:noreply,
         socket
         |> assign(:org, org)
         |> assign(:form, to_form(changeset))
         |> put_flash(:info, "Organization updated successfully")}

      {:error, changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  # Everything comes as an empty text, and Ecto reads one as the default of the field
  defp read(%{"activity_days" => ""} = params), do: %{params | "activity_days" => nil}
  defp read(params), do: params

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      icon="hero-building-office-2"
      icon_class="text-accent-blue"
      title="Organization Settings"
    />
    <.page>
      <.org_settings_tabs current_scope={@current_scope} active={tab_active(@live_action)} />

      <.dashboard
        :if={@live_action != :general}
        tab={@live_action}
        base_path={@base_path}
        period={@period}
        summary={@summary}
        metrics={@metrics}
        org_path={org_path(@current_scope)}
      />

      <.form
        :let={f}
        :if={@live_action == :general}
        for={@form}
        id="org-settings-form"
        phx-change="validate"
        phx-submit="save"
        class="max-w-3xl space-y-4"
      >
        <.panel variant="divided" padding="none">
          <.form_section title="General" icon="hero-building-office-2" icon_class="text-accent-blue">
            <div class="space-y-4">
              <.input field={f[:name]} type="text" label="Organization Name" required />
              <.input field={f[:slug]} type="text" label="Slug" disabled />
            </div>
          </.form_section>
          <.form_section title="Activity" icon="hero-queue-list" icon_class="text-accent-sky">
            <.form_choice label="For how long to keep who did what">
              <input type="hidden" name={f[:activity_days].name} value={f[:activity_days].value} />
              <.choice_tiles
                options={@activity_choices}
                selected={to_string(f[:activity_days].value)}
                event="choose"
                field="activity_days"
                label="For how long to keep the activity"
                cols="4"
              />
            </.form_choice>
          </.form_section>
        </.panel>
        <.form_actions spacing="tight">
          <.button type="submit" variant="primary">Save Changes</.button>
        </.form_actions>
      </.form>
    </.page>
    """
  end

  defp tab_active(action) when action in @dashboard_actions, do: "dashboard"

  defp tab_active(:general), do: "general"

  @doc """
  Shared tab navigation for org settings pages.
  Used by OrgSettingsLive, OrgMemberLive and ActivityLive.
  """
  attr :current_scope, :map, required: true
  attr :active, :string, required: true

  @spec org_settings_tabs(map()) :: Phoenix.LiveView.Rendered.t()
  def org_settings_tabs(assigns) do
    ~H"""
    <nav class="flex gap-1 border-b">
      <.settings_tab
        label="Dashboard"
        href={org_path(@current_scope)}
        active={@active == "dashboard"}
      />
      <.settings_tab
        label="General"
        href={org_path(@current_scope, "/settings/general")}
        active={@active == "general"}
      />
      <.settings_tab
        label="Members"
        href={org_path(@current_scope, "/members")}
        active={@active == "members"}
      />
      <.settings_tab
        :if={Policy.authorize?(:organization_audit, @current_scope, @current_scope.organization)}
        label="Activity"
        href={org_path(@current_scope, "/activity")}
        active={@active == "activity"}
      />
    </nav>
    """
  end

  attr :label, :string, required: true
  attr :href, :string, required: true
  attr :active, :boolean, default: false

  defp settings_tab(assigns) do
    ~H"""
    <.link
      navigate={@href}
      class={[
        "px-4 py-2 text-sm font-medium border-b-2 -mb-px transition-colors",
        if(@active,
          do: "border-primary text-foreground",
          else: "border-transparent text-muted-foreground hover:text-foreground hover:border-border"
        )
      ]}
    >
      {@label}
    </.link>
    """
  end
end

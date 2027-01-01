defmodule BlackboexWeb.OrgSettingsLive do
  @moduledoc """
  The settings of an organization: its name, and for how long it keeps who did what.
  """

  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection

  alias Blackboex.Organizations

  @activity_choices [
    {"90", "90 days", "hero-calendar-days"},
    {"180", "180 days", "hero-calendar"},
    {"365", "1 year", "hero-archive-box"},
    {"", "Everything", "hero-circle-stack"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    org = socket.assigns.current_scope.organization

    {:ok,
     assign(socket,
       page_title: "#{org.name} Settings",
       org: org,
       activity_choices: @activity_choices,
       form: to_form(Organizations.Organization.changeset(org, %{}))
     )}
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
      icon="hero-cog-6-tooth"
      icon_class="text-accent-blue"
      title="Organization settings"
    />
    <.page>
      <.form
        :let={f}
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
end

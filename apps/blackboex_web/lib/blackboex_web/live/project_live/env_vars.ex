defmodule BlackboexWeb.ProjectLive.EnvVars do
  @moduledoc """
  Project-scoped LiveView for managing generic env vars (`kind = "env"`).

  - Lists env vars for the current project, with values always masked.
  - Create form validates name format + value length.
  - Update is value-only (name is immutable to avoid breaking references in
    generated code and flows).
  - Delete requires confirmation.

  Access is enforced by the `SetProjectFromUrl` on_mount hook.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Modal
  import BlackboexWeb.Components.Shared.SettingsTabs

  alias Blackboex.ProjectEnvVars
  alias Blackboex.ProjectEnvVars.ProjectEnvVar
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Things

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope
    org = scope.organization
    project = scope.project

    env_vars = if project, do: ProjectEnvVars.list_env_vars(project.id), else: []

    {:ok,
     socket
     |> assign(:page_title, "Env Vars")
     |> assign(:org, org)
     |> assign(:project, project)
     |> assign(:env_vars, env_vars)
     |> assign(:uses, if(project, do: ProjectEnvVars.uses(project.id), else: %{}))
     |> assign(:show_create_modal, false)
     |> assign(:edit_id, nil)
     |> assign(:delete_id, nil)
     |> assign(:create_form, to_form(%{"name" => "", "value" => ""}, as: :env_var))
     |> assign(:edit_form, nil)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-variable" icon_class="text-accent-violet" title="Env Vars">
      <:actions>
        <.button variant="primary" phx-click="open_create_modal">
          <.icon name="hero-plus" class="mr-2 size-4 text-accent-emerald" /> New Env Var
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.settings_tabs active={:env_vars} scope={@current_scope} />

      <p class="text-sm text-muted-foreground">
        Read them with <code>env("NAME")</code>
        in APIs, <code>env["NAME"]</code>
        in playgrounds and Elixir steps, and <code>{"{{env.NAME}}"}</code> in the other flow fields.
      </p>

      <%= if @env_vars == [] do %>
        <.empty_state
          icon="hero-variable"
          icon_class="text-accent-violet"
          title="No env vars yet"
          description="Create a variable to pass config to your APIs, flows or playgrounds."
        />
      <% else %>
        <.table id="env-vars" rows={@env_vars}>
          <:col :let={ev} label="Name">
            <span class="block max-w-xs truncate font-mono text-xs lg:max-w-lg" title={ev.name}>{ev.name}</span>
          </:col>
          <:col :let={_ev} label="Value">
            <span class="font-mono text-xs text-muted-foreground" data-role="masked-value">
              ••••••••
            </span>
          </:col>
          <:col :let={ev} label="Used by">
            <.env_uses uses={@uses[ev.name] || []} base={project_path(@current_scope, "")} />
          </:col>
          <:col :let={ev} label="Created">
            <span class="text-xs text-muted-foreground">
              <.local_time id={"env-var-#{ev.id}-created"} at={ev.inserted_at} show="day" />
            </span>
          </:col>
          <:action :let={ev}>
            <div class="flex items-center gap-2">
              <.button
                variant="ghost"
                size="compact"
                phx-click="open_edit_modal"
                phx-value-id={ev.id}
                data-role="edit-env-var"
              >
                Edit
              </.button>
              <.button
                variant="ghost"
                size="compact"
                class="link-destructive"
                phx-click="open_delete_modal"
                phx-value-id={ev.id}
                data-role="delete-env-var"
              >
                Delete
              </.button>
            </div>
          </:action>
        </.table>
      <% end %>

      <%!-- Create Modal --%>
      <.modal show={@show_create_modal} on_close="close_create_modal" title="Create Env Var">
        <.form
          :let={f}
          for={@create_form}
          phx-submit="create_env_var"
          phx-change="validate_create"
          id="create-env-var-form"
          class="space-y-4"
        >
          <.input
            field={f[:name]}
            type="text"
            label="Name"
            placeholder="MY_API_TOKEN"
            required
            maxlength="255"
          />
          <.input
            field={f[:value]}
            type="text"
            label="Value"
            autocomplete="off"
            required
          />
          <p class="text-xs text-muted-foreground">
            The name has letters, numbers and underscores. The value is encrypted, and nobody can
            read it here after you create it.
          </p>
          <.form_actions spacing="tight">
            <.button type="button" variant="outline" phx-click="close_create_modal">
              Cancel
            </.button>
            <.button type="submit" variant="primary">
              <.icon name="hero-check" class="mr-1.5 size-3.5 text-accent-emerald" /> Create
            </.button>
          </.form_actions>
        </.form>
      </.modal>

      <%!-- Edit Modal --%>
      <.modal
        :if={@edit_id && @edit_form}
        show={true}
        on_close="close_edit_modal"
        title="Edit Env Var"
      >
        <.form
          :let={f}
          for={@edit_form}
          phx-submit="update_env_var"
          phx-change="validate_update"
          id={"edit-env-var-form-#{@edit_id}"}
          class="space-y-4"
        >
          <input type="hidden" name="_id" value={@edit_id} />
          <.input field={f[:name]} type="text" label="Name" disabled />
          <.input field={f[:value]} type="text" label="New value" autocomplete="off" required />
          <p class="text-xs text-muted-foreground">
            The name stays, because code can use it. For another name, create another variable.
          </p>
          <.form_actions spacing="tight">
            <.button type="button" variant="outline" phx-click="close_edit_modal">
              Cancel
            </.button>
            <.button type="submit" variant="primary">
              <.icon name="hero-check" class="mr-1.5 size-3.5 text-accent-emerald" /> Save
            </.button>
          </.form_actions>
        </.form>
      </.modal>

      <%!-- Delete Modal --%>
      <.modal
        :if={@delete_id}
        show={true}
        on_close="close_delete_modal"
        title={"Delete #{name_of(@env_vars, @delete_id)}?"}
      >
        <div class="space-y-4">
          <%= if uses = uses_of(@env_vars, @uses, @delete_id) do %>
            <p class="text-sm">These read it, and will not get a value anymore:</p>
            <.env_uses uses={uses} base={project_path(@current_scope, "")} />
          <% else %>
            <p class="text-sm">Nothing in this project reads it.</p>
          <% end %>
          <p class="text-sm text-muted-foreground">There is no way back.</p>
          <.form_actions spacing="tight">
            <.button type="button" variant="outline" phx-click="close_delete_modal">
              Cancel
            </.button>
            <.button
              type="button"
              variant="destructive"
              phx-click="confirm_delete_env_var"
              phx-value-id={@delete_id}
              data-role="confirm-delete-env-var"
            >
              <.icon name="hero-trash" class="mr-1.5 size-3.5" /> Delete
            </.button>
          </.form_actions>
        </div>
      </.modal>
    </.page>
    """
  end

  attr :uses, :list, required: true
  attr :base, :string, required: true

  defp env_uses(assigns) do
    ~H"""
    <span :if={@uses == []} class="text-xs text-muted-foreground">Nothing yet</span>
    <ul :if={@uses != []} class="flex flex-wrap gap-x-3 gap-y-1" data-role="env-var-uses">
      <li :for={%{kind: kind, thing: thing} <- @uses}>
        <.link
          navigate={Things.path(kind, "#{@base}/#{kind}", thing)}
          class="inline-flex items-center gap-1.5 text-xs hover:underline"
        >
          <.icon name={Areas.get(kind).icon} class={"size-3.5 text-#{Areas.get(kind).color}"} />
          {thing.name}
        </.link>
      </li>
    </ul>
    """
  end

  defp uses_of(env_vars, uses, id), do: uses[name_of(env_vars, id)]
  defp name_of(env_vars, id), do: Enum.find_value(env_vars, &(&1.id == id && &1.name))

  # ── Create ──────────────────────────────────────────────────────────────

  @impl true
  def handle_event("open_create_modal", _params, socket) do
    {:noreply,
     socket
     |> assign(:show_create_modal, true)
     |> assign(:create_form, to_form(%{"name" => "", "value" => ""}, as: :env_var))}
  end

  @impl true
  def handle_event("close_create_modal", _params, socket) do
    {:noreply, assign(socket, :show_create_modal, false)}
  end

  @impl true
  def handle_event("validate_create", %{"env_var" => params}, socket) do
    changeset =
      %ProjectEnvVar{}
      |> ProjectEnvVar.changeset(Map.merge(params, scope_attrs(socket)))
      |> Map.put(:action, :validate)

    {:noreply, assign(socket, :create_form, to_form(changeset, as: :env_var))}
  end

  @impl true
  def handle_event("create_env_var", %{"env_var" => params}, socket) do
    attrs = Map.merge(params, scope_attrs(socket))

    case ProjectEnvVars.create(attrs) do
      {:ok, _env_var} ->
        project = socket.assigns.project
        env_vars = ProjectEnvVars.list_env_vars(project.id)

        {:noreply,
         socket
         |> assign(:env_vars, env_vars)
         |> assign(:show_create_modal, false)
         |> assign(:create_form, to_form(%{"name" => "", "value" => ""}, as: :env_var))
         |> put_flash(:info, "Env var created")}

      {:error, changeset} ->
        {:noreply,
         socket
         |> assign(:create_form, to_form(changeset, as: :env_var))}
    end
  end

  # ── Edit ────────────────────────────────────────────────────────────────

  @impl true
  def handle_event("open_edit_modal", %{"id" => id}, socket) do
    project = socket.assigns.project

    case Enum.find(socket.assigns.env_vars, &(&1.id == id)) do
      nil ->
        {:noreply, put_flash(socket, :error, "Env var not found")}

      env_var when env_var.project_id != project.id ->
        {:noreply, put_flash(socket, :error, "Env var not found")}

      env_var ->
        form_data = %{"name" => env_var.name, "value" => ""}

        {:noreply,
         socket
         |> assign(:edit_id, env_var.id)
         |> assign(:edit_form, to_form(form_data, as: :env_var))}
    end
  end

  @impl true
  def handle_event("close_edit_modal", _params, socket) do
    {:noreply, assign(socket, edit_id: nil, edit_form: nil)}
  end

  @impl true
  def handle_event("validate_update", %{"env_var" => params}, socket) do
    case find_env_var(socket, socket.assigns.edit_id) do
      nil ->
        {:noreply,
         socket
         |> assign(edit_id: nil, edit_form: nil)
         |> put_flash(:error, "Env var no longer exists")}

      env_var ->
        changeset =
          env_var
          |> ProjectEnvVar.changeset(Map.take(params, ["value"]))
          |> Map.put(:action, :validate)

        form = to_form(changeset, as: :env_var)
        # Keep the name visible (changeset cast drops it since it didn't change)
        {:noreply, assign(socket, :edit_form, form)}
    end
  end

  @impl true
  def handle_event("update_env_var", %{"env_var" => params, "_id" => id}, socket) do
    project = socket.assigns.project

    case find_env_var(socket, id) do
      nil ->
        {:noreply, put_flash(socket, :error, "Env var not found")}

      env_var when env_var.project_id != project.id ->
        {:noreply, put_flash(socket, :error, "Env var not found")}

      env_var ->
        case ProjectEnvVars.update(env_var, Map.take(params, ["value"])) do
          {:ok, _updated} ->
            env_vars = ProjectEnvVars.list_env_vars(project.id)

            {:noreply,
             socket
             |> assign(:env_vars, env_vars)
             |> assign(:edit_id, nil)
             |> assign(:edit_form, nil)
             |> put_flash(:info, "Env var updated")}

          {:error, changeset} ->
            {:noreply, assign(socket, :edit_form, to_form(changeset, as: :env_var))}
        end
    end
  end

  # ── Delete ──────────────────────────────────────────────────────────────

  @impl true
  def handle_event("open_delete_modal", %{"id" => id}, socket) do
    {:noreply, assign(socket, :delete_id, id)}
  end

  @impl true
  def handle_event("close_delete_modal", _params, socket) do
    {:noreply, assign(socket, :delete_id, nil)}
  end

  @impl true
  def handle_event("confirm_delete_env_var", %{"id" => id}, socket) do
    project = socket.assigns.project

    case find_env_var(socket, id) do
      nil ->
        {:noreply,
         socket
         |> assign(:delete_id, nil)
         |> put_flash(:error, "Env var not found")}

      env_var when env_var.project_id != project.id ->
        {:noreply,
         socket
         |> assign(:delete_id, nil)
         |> put_flash(:error, "Env var not found")}

      env_var ->
        case ProjectEnvVars.delete(env_var) do
          {:ok, _} ->
            env_vars = ProjectEnvVars.list_env_vars(project.id)

            {:noreply,
             socket
             |> assign(:env_vars, env_vars)
             |> assign(:delete_id, nil)
             |> put_flash(:info, "Env var deleted")}

          {:error, _reason} ->
            {:noreply,
             socket
             |> assign(:delete_id, nil)
             |> put_flash(:error, "Failed to delete env var")}
        end
    end
  end

  # ── Helpers ─────────────────────────────────────────────────────────────

  defp scope_attrs(socket) do
    scope = socket.assigns.current_scope

    %{
      "project_id" => scope.project.id,
      "organization_id" => scope.organization.id,
      "kind" => "env"
    }
  end

  defp find_env_var(socket, id), do: Enum.find(socket.assigns.env_vars, &(&1.id == id))
end

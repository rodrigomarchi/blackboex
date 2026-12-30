defmodule BlackboexWeb.FormLive.Edit do
  @moduledoc """
  Changes how a form looks, who opens it and what happens after, with the form at the side as
  people see it. Publishing saves it too.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.FormFieldEditor
  import BlackboexWeb.Components.Interfaces.FormView
  import BlackboexWeb.Components.Interfaces.InterfaceCard, only: [interface_status: 1]
  import BlackboexWeb.Components.Interfaces.PublicFrame
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.ColorSwatches
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.FormLive.Helpers

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias Ecto.Changeset

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    socket = assign(socket, base: project_path(scope, "/forms"), form: nil)

    {:ok,
     with_form(socket, id, fn form ->
       count = Interfaces.answer_counts([form], 1)[form.id].total

       socket
       |> assign(
         page_title: form.title,
         flow_path: project_path(scope, "/flows/#{form.flow.id}/edit"),
         tabs: tabs(socket.assigns.base, form, count),
         saved: form,
         publish_error: nil
       )
       |> put_params(%{})
     end)}
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("validate", %{"form" => params}, socket),
    do: {:noreply, put_params(socket, Map.merge(socket.assigns.params, params))}

  def handle_event("choose", %{"field" => field, "value" => value}, socket)
      when field in ~w(color access ending),
      do: {:noreply, put_params(socket, Map.put(socket.assigns.params, field, value))}

  def handle_event("save", _params, socket) do
    case save(socket) do
      {:ok, socket} -> {:noreply, put_flash(socket, :info, "Form saved.")}
      {:error, socket} -> {:noreply, socket}
    end
  end

  def handle_event("publish", _params, socket) do
    with {:ok, socket} <- save(socket),
         {:ok, form} <- Interfaces.publish(socket.assigns.saved) do
      {:noreply, assign(socket, saved: form, publish_error: nil)}
    else
      {:error, %Phoenix.LiveView.Socket{} = socket} ->
        {:noreply, socket}

      {:error, reason} ->
        message = if is_binary(reason), do: reason, else: "The flow could not be activated"
        {:noreply, assign(socket, publish_error: message)}
    end
  end

  def handle_event("unpublish", _params, socket) do
    {:ok, form} = Interfaces.unpublish(socket.assigns.saved)
    {:noreply, assign(socket, saved: form)}
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(%{form: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.page_header title={@saved.title} back_path={@base} back_label="All forms">
      <:badge><.interface_status interface={@saved} /></:badge>
      <:actions>
        <.link_tabs tabs={@tabs} active={:design} size="sm" />
        <span class="mx-1 h-5 w-px bg-border" />
        <.button
          variant={if @saved.published, do: "primary", else: "outline"}
          size="sm"
          type="submit"
          form="form-editor"
          disabled={!@changed?}
          data-testid="form-save"
        >
          Save
        </.button>
        <.button
          :if={!Interfaces.open?(@saved)}
          variant="primary"
          size="sm"
          phx-click="publish"
          data-testid="form-publish"
        >
          <.icon name="hero-rocket-launch" class="size-4" /> Publish
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.outcome
        :if={@publish_error}
        tone="error"
        icon="hero-exclamation-triangle"
        title="The flow is not ready, so the form was not published"
        data-role="publish-error"
      >
        <p>{@publish_error}</p>
        <:actions>
          <.button variant="outline" size="compact" navigate={@flow_path}>Open the flow</.button>
        </:actions>
      </.outcome>

      <div class="grid items-start gap-6 lg:grid-cols-[1fr_24rem]">
        <.form
          for={@form}
          id="form-editor"
          phx-change="validate"
          phx-submit="save"
          autocomplete="off"
        >
          <.panel variant="divided" padding="none">
            <.form_section title="Page" icon="hero-document-text" icon_class="text-accent-sky">
              <.input field={@form[:title]} label="Title" phx-debounce="200" />
              <.input
                field={@form[:description]}
                type="textarea"
                rows="3"
                label="Description"
                placeholder="What it is for, and what happens after"
                phx-debounce="200"
              />
              <.form_choice label="Color">
                <.color_swatches
                  colors={Interface.colors()}
                  selected={@draft.color}
                  event="choose"
                />
              </.form_choice>
            </.form_section>

            <.form_section title="Fields" icon="hero-queue-list" icon_class="text-accent-violet">
              <.link_tile
                :if={@fields == []}
                navigate={@flow_path}
                title="Add fields in the flow"
                description="The form asks for what the Start step needs, and it has no fields yet"
                dashed
              >
                <:media><.icon name="hero-plus-circle" class="size-6 text-accent-violet" /></:media>
              </.link_tile>
              <div :if={@fields != []} class="space-y-3">
                <.form_field_editor fields={@fields} name="form[fields]" />
                <.hint :if={Enum.any?(@fields, &(&1.type == "json"))} tone="warning">
                  People have to write JSON in a field. To avoid it, give the field its own fields
                  in the Start step.
                </.hint>
                <.hint>
                  They come from the Start step of <.link navigate={@flow_path} class="link-primary">{@draft.flow.name}</.link>. Add
                  or remove them there.
                </.hint>
              </div>
            </.form_section>

            <.form_section
              title="After"
              icon="hero-check-circle"
              icon_class="text-accent-emerald"
            >
              <div class="space-y-4">
                <.input field={@form[:submit_label]} label="Button" phx-debounce="200" />
                <.form_choice label="When it is sent, show">
                  <.choice_tiles
                    options={[
                      {"message", "A message", "hero-chat-bubble-bottom-center-text"},
                      {"result", "The answer of the flow", "hero-sparkles"}
                    ]}
                    selected={@draft.ending}
                    event="choose"
                    field="ending"
                    label="What to show after"
                    cols="2"
                  />
                </.form_choice>
                <.input
                  :if={@draft.ending == "message"}
                  field={@form[:done_message]}
                  type="textarea"
                  rows="2"
                  label="Message"
                  phx-debounce="200"
                />
                <.hint :if={@draft.ending == "result"}>
                  The person waits a little and sees what the End step gives. Do not put there what
                  only you should see.
                </.hint>
              </div>
            </.form_section>

            <.form_section title="Who" icon="hero-user-group" icon_class="text-accent-amber">
              <div class="space-y-4">
                <.choice_tiles
                  options={[
                    {"public", "Anyone with the link", "hero-globe-alt"},
                    {"project", "Only the project", "hero-lock-closed"}
                  ]}
                  selected={@draft.access}
                  event="choose"
                  field="access"
                  label="Who can open it"
                  cols="2"
                />
                <div :if={@draft.access == "public"} class="max-w-60">
                  <.input
                    field={@form[:hourly_limit]}
                    type="number"
                    min="1"
                    max="10000"
                    label="Answers in one hour, at most"
                    phx-debounce="200"
                  />
                </div>
                <.hint :if={@draft.access == "public"}>
                  After that, the form waits. It protects your flow from abuse.
                </.hint>
                <.hint :if={@draft.access == "project"}>
                  People log in first. The flow gets the email of who answered in <code class="font-mono text-foreground">submitted_by</code>.
                </.hint>
              </div>
            </.form_section>
          </.panel>
        </.form>

        <aside class="space-y-4 lg:sticky lg:top-0">
          <div :if={Interfaces.open?(@saved)} class="space-y-2" data-role="share">
            <.copy_link url={form_url(@saved)} />
            <div class="flex items-center justify-between">
              <.hint :if={@changed?} tone="warning">People still see the last saved form.</.hint>
              <.hint :if={!@changed?} icon="hero-signal-mini">It takes answers now.</.hint>
              <button
                type="button"
                phx-click="unpublish"
                class="text-xs text-muted-foreground hover:text-foreground hover:underline"
                data-testid="form-unpublish"
              >
                Stop
              </button>
            </div>
          </div>
          <.hint :if={!Interfaces.open?(@saved) and @saved.flow.status != "active"}>
            When you publish it, the flow {@saved.flow.name} becomes active too.
          </.hint>

          <div class="overflow-hidden rounded-xl border" data-role="form-preview">
            <div class="flex items-center gap-1.5 border-b bg-card px-3 py-2">
              <span :for={_ <- 1..3} class="size-2 rounded-full bg-muted-foreground/30" />
              <span class="ml-2 text-2xs text-muted-foreground">How people see it</span>
            </div>
            <.public_frame color={@draft.color} class="p-4">
              <.sheet title={@draft.title || ""} description={@draft.description} level="h2">
                <.form_view id="form-preview" form={@draft} fields={@fields} preview />
              </.sheet>
            </.public_frame>
          </div>
        </aside>
      </div>
    </.page>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp put_params(socket, params) do
    changeset = Interfaces.change(socket.assigns.saved, params)
    draft = Changeset.apply_changes(changeset)

    assign(socket,
      params: params,
      changed?: changeset.changes != %{},
      form: to_form(changeset, as: :form, action: params != %{} && :validate),
      draft: draft,
      fields: Interfaces.fields(draft)
    )
  end

  defp save(%{assigns: %{saved: form, params: params}} = socket) do
    case Interfaces.update(form, params) do
      {:ok, form} ->
        {:ok, socket |> assign(saved: form, page_title: form.title) |> put_params(%{})}

      {:error, changeset} ->
        {:error, assign(socket, form: to_form(changeset, as: :form))}
    end
  end
end

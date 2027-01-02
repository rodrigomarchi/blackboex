defmodule BlackboexWeb.InterfaceLive.Edit do
  @moduledoc """
  Changes how a form or a chat looks, what it asks or says, and who opens it, with the page at the
  side as people see it. Publishing saves it too.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Interfaces.ChatSettings
  import BlackboexWeb.Components.Interfaces.ChatView
  import BlackboexWeb.Components.Interfaces.EmbedSettings
  import BlackboexWeb.Components.Interfaces.FormSettings
  import BlackboexWeb.Components.Interfaces.FormView
  import BlackboexWeb.Components.Interfaces.InterfaceStatus, only: [interface_status: 1]
  import BlackboexWeb.Components.Interfaces.PublicFrame
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.ColorSwatches
  import BlackboexWeb.Components.Shared.CopyLink
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.LinkTabs
  import BlackboexWeb.Components.Shared.LinkTile
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.ThingHeader
  import BlackboexWeb.InterfaceLive.Helpers

  alias Blackboex.Interfaces
  alias Blackboex.Interfaces.Interface
  alias BlackboexWeb.FileUploads
  alias Ecto.Changeset

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope
    socket = socket |> assign_kind() |> assign(form: nil)

    {:ok,
     with_interface(socket, id, fn interface ->
       socket
       |> allow_files(interface)
       |> assign(
         page_title: interface.title,
         flow_path: project_path(scope, "/flows/#{interface.flow.id}/edit"),
         tabs: tabs(socket.assigns.base, interface, uses(interface)),
         data: data(interface, scope),
         missing_ai: Interfaces.missing_ai?(interface),
         integrations_path: project_path(scope, "/settings/integrations"),
         saved: interface,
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
      when field in ~w(color look access ending),
      do: {:noreply, put_params(socket, Map.put(socket.assigns.params, field, value))}

  def handle_event("save", _params, socket) do
    case save(socket) do
      {:ok, socket} -> {:noreply, put_flash(socket, :info, "Saved.")}
      {:error, socket} -> {:noreply, socket}
    end
  end

  def handle_event("publish", _params, socket) do
    with {:ok, socket} <- save(socket),
         {:ok, saved} <- Interfaces.publish(socket.assigns.saved) do
      {:noreply, assign(socket, saved: saved, publish_error: nil)}
    else
      {:error, %Phoenix.LiveView.Socket{} = socket} ->
        {:noreply, socket}

      {:error, reason} ->
        message = if is_binary(reason), do: reason, else: "The flow could not be activated"
        {:noreply, assign(socket, publish_error: message)}
    end
  end

  def handle_event("unpublish", _params, socket) do
    {:ok, saved} = Interfaces.unpublish(socket.assigns.saved)
    {:noreply, assign(socket, saved: saved)}
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(%{form: nil} = assigns), do: ~H""

  def render(assigns) do
    ~H"""
    <.thing_header kind={@kind} thing={@saved} scope={@current_scope}>
      <:badge><.interface_status interface={@saved} /></:badge>
      <:actions>
        <.link_tabs tabs={@tabs} active={:design} size="sm" />
        <span class="mx-1 h-5 w-px bg-border" />
        <.button
          variant={if @saved.published, do: "primary", else: "outline"}
          size="sm"
          type="submit"
          form="interface-editor"
          disabled={!@changed?}
          data-testid="interface-save"
        >
          Save
        </.button>
        <.button
          :if={!Interfaces.open?(@saved)}
          variant="primary"
          size="sm"
          phx-click="publish"
          data-testid="interface-publish"
        >
          <.icon name="hero-rocket-launch" class="size-4" /> Publish
        </.button>
      </:actions>
    </.thing_header>
    <.page>
      <.outcome
        :if={@publish_error}
        tone="error"
        icon="hero-exclamation-triangle"
        title={"The flow is not ready, so the #{@about.name} was not published"}
        data-role="publish-error"
      >
        <p>{@publish_error}</p>
        <:actions>
          <.button variant="outline" size="compact" navigate={@flow_path}>Open the flow</.button>
        </:actions>
      </.outcome>
      <.outcome
        :if={@missing_ai}
        tone="warning"
        icon="hero-key"
        title="Its flow uses AI, and this project has no AI provider yet"
        data-role="missing-ai"
      >
        <p>Until you connect one, people get no answer.</p>
        <:actions>
          <.button variant="outline" size="compact" navigate={@integrations_path}>
            Connect a provider
          </.button>
        </:actions>
      </.outcome>

      <div class="grid items-start gap-6 lg:grid-cols-[1fr_24rem]">
        <.form
          for={@form}
          id="interface-editor"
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
              <div class="space-y-4">
                <.form_choice label="Color">
                  <.color_swatches
                    colors={Interface.colors()}
                    selected={@draft.color}
                    event="choose"
                  />
                </.form_choice>
                <.form_choice label="Look">
                  <.choice_tiles
                    options={[{"dark", "Dark", "hero-moon"}, {"light", "Light", "hero-sun"}]}
                    selected={@draft.look}
                    event="choose"
                    field="look"
                    label="Look"
                    cols="2"
                  />
                </.form_choice>
              </div>
            </.form_section>

            <.form_settings
              :if={@draft.kind == "form"}
              form={@form}
              draft={@draft}
              fields={@fields}
              flow_path={@flow_path}
            />
            <.chat_settings
              :if={@draft.kind == "chat"}
              form={@form}
              draft={@draft}
              suggestions={@params["suggestions"] || @draft.suggestions}
              problem={Interfaces.chat_problem(@draft.flow)}
              flow_path={@flow_path}
            />

            <.form_section
              :if={@data != []}
              title="Data"
              icon="hero-circle-stack"
              icon_class="text-accent-teal"
            >
              <div class="space-y-3">
                <.link_tile
                  :for={item <- @data}
                  navigate={item.path}
                  title={item.name}
                  description={item.description}
                  data-role="interface-data"
                >
                  <:media><.icon_badge icon={item.icon} color={item.color} /></:media>
                </.link_tile>
                <.hint>Its flow uses this data. Open it to see or change what is there.</.hint>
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
                    label={@about.limit}
                    phx-debounce="200"
                  />
                </div>
                <.hint :if={@draft.access == "public"}>
                  After that, the {@about.name} waits. It protects your flow from abuse.
                </.hint>
                <.hint :if={@draft.access == "project"}>
                  People log in first. The flow gets the email of the person in <code class="font-mono text-foreground">submitted_by</code>.
                </.hint>
              </div>
            </.form_section>

            <.embed_settings
              form={@form}
              draft={@draft}
              sites={@params["sites"] || @draft.sites}
              code={embed_code(@saved)}
              example_path={
                if @saved.access == "public" and Interfaces.open?(@saved),
                  do: url(~p"/embed/#{@saved.token}/site")
              }
            />
          </.panel>
        </.form>

        <aside class="space-y-4 lg:sticky lg:top-0">
          <div
            :if={Interfaces.open?(@saved)}
            class="z-10 space-y-2 bg-background py-2 lg:sticky lg:top-0"
            data-role="share"
          >
            <.copy_link url={public_url(@saved)} />
            <div class="flex items-center justify-between">
              <.hint :if={@changed?} tone="warning">People still see what you saved last.</.hint>
              <.hint :if={!@changed?} icon="hero-signal-mini">It works now.</.hint>
              <button
                type="button"
                phx-click="unpublish"
                class="text-xs text-muted-foreground hover:text-foreground hover:underline"
                data-testid="interface-unpublish"
              >
                Stop
              </button>
            </div>
          </div>
          <.hint :if={!Interfaces.open?(@saved) and @saved.flow.status != "active"}>
            When you publish it, the flow {@saved.flow.name} becomes active too.
          </.hint>

          <div class="overflow-hidden rounded-xl border" data-role="interface-preview">
            <div class="flex items-center gap-1.5 border-b bg-card px-3 py-2">
              <span :for={_ <- 1..3} class="size-2 rounded-full bg-muted-foreground/30" />
              <span class="ml-2 text-2xs text-muted-foreground">How people see it</span>
            </div>
            <.public_frame
              :if={@draft.kind == "chat"}
              color={@draft.color}
              look={@draft.look}
              class="h-120 p-4"
            >
              <.chat_view
                id="chat-preview"
                chat={@draft}
                turns={[]}
                upload={@draft.accept_files && @uploads.files}
                preview
              />
            </.public_frame>
            <.public_frame
              :if={@draft.kind == "form"}
              color={@draft.color}
              look={@draft.look}
              class="p-4"
            >
              <.sheet title={@draft.title || ""} description={@draft.description} level="h2">
                <.form_view
                  id="form-preview"
                  form={@draft}
                  fields={@fields}
                  uploads={assigns[:uploads] || %{}}
                  preview
                />
              </.sheet>
            </.public_frame>
          </div>
          <.embed_preview :if={@draft.access == "public" and @draft.sites != []} draft={@draft} />
        </aside>
      </div>
    </.page>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp uses(%{kind: "chat"} = chat), do: Interfaces.count_conversations(chat)
  defp uses(form), do: Interfaces.use_counts([form], 1)[form.id].total

  # What its flow reads or changes, to open it from here
  defp data(interface, scope) do
    tables =
      for {table, rows} <- Interfaces.tables(interface),
          do: %{
            name: table.name,
            path: project_path(scope, "/tables/#{table.id}"),
            description: if(rows == 1, do: "1 row", else: "#{rows} rows"),
            icon: "hero-table-cells",
            color: "accent-teal"
          }

    collections =
      for {collection, count} <- Interfaces.collections(interface),
          do: %{
            name: collection.name,
            path: project_path(scope, "/knowledge/#{collection.id}"),
            description: if(count == 1, do: "1 document", else: "#{count} documents"),
            icon: "hero-book-open",
            color: "accent-amber"
          }

    tables ++ collections
  end

  # The preview shows where people choose the files
  defp allow_files(socket, %{kind: "chat", flow: flow}),
    do: FileUploads.allow(socket, :files, flow.project_id)

  defp allow_files(socket, form),
    do: FileUploads.allow_fields(socket, Interfaces.fields(form), form.flow.project_id)

  defp put_params(socket, params) do
    changeset = Interfaces.change(socket.assigns.saved, params)
    draft = Changeset.apply_changes(changeset)

    assign(socket,
      params: params,
      changed?: changeset.changes != %{},
      form: to_form(changeset, as: :form, action: params != %{} && :validate),
      draft: draft,
      fields: if(draft.kind == "form", do: Interfaces.fields(draft), else: [])
    )
  end

  defp save(%{assigns: %{saved: saved, params: params}} = socket) do
    case Interfaces.update(saved, params) do
      {:ok, saved} ->
        {:ok, socket |> assign(saved: saved, page_title: saved.title) |> put_params(%{})}

      {:error, changeset} ->
        {:error, assign(socket, form: to_form(changeset, as: :form))}
    end
  end
end

defmodule BlackboexWeb.FormLive.Index do
  @moduledoc "The forms of a project, and the ways to make another one: ready to use, or from a flow."
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, BlackboexWeb.FormLive.Helpers}

  import BlackboexWeb.Components.Interfaces.InterfaceCard
  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.UI.SectionHeading
  import BlackboexWeb.FormLive.Helpers

  alias Blackboex.Flows
  alias Blackboex.Interfaces

  @days 14

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(
       page_title: "Forms",
       base: project_path(scope, "/forms"),
       starters: Interfaces.starters(),
       flows: Flows.list_for_project(scope.project.id, limit: 1000),
       search: ""
     )
     |> load()}
  end

  @impl true
  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_event("start_from", %{"id" => id}, socket) do
    %{project: project, user: user} = socket.assigns.current_scope
    created(socket, Interfaces.create_from_starter(project, user, id))
  end

  def handle_event("search_flows", %{"search" => search}, socket),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("pick_flow", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.flows, &(&1.id == id)) do
      nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
      flow -> created(socket, Interfaces.create(flow, "form"))
    end
  end

  def handle_event("delete_form", %{"id" => id}, socket) do
    {:noreply,
     with_form(socket, id, fn form ->
       {:ok, _form} = Interfaces.delete(form)
       socket |> put_flash(:info, "#{form.title} deleted.") |> load()
     end)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      icon="hero-clipboard-document-list"
      icon_class="text-accent-rose"
      title={if @live_action == :new, do: "New form", else: "Forms"}
      back_path={@live_action == :new && @base}
      back_label="All forms"
    >
      <:actions>
        <.button
          :if={@live_action == :index and @forms != []}
          variant="primary"
          size="sm"
          patch={"#{@base}/new"}
          data-testid="form-new"
        >
          <.icon name="hero-plus" class="size-4" /> New form
        </.button>
      </:actions>
    </.page_header>

    <.page>
      <.start_points
        :if={@live_action == :new or @forms == []}
        starters={@starters}
        flows={@flows}
        search={@search}
      />

      <div
        :if={@live_action == :index and @forms != []}
        class="grid gap-5 md:grid-cols-2 xl:grid-cols-3"
      >
        <.interface_card
          :for={form <- @forms}
          interface={form}
          path={"#{@base}/#{form.id}"}
          uses_path={"#{@base}/#{form.id}/answers"}
          url={form_url(form)}
          count={@counts[form.id]}
          unit={if @counts[form.id].total == 1, do: "answer", else: "answers"}
        >
          <:picture>
            <p class="truncate text-2xs font-semibold">{form.title}</p>
            <div
              :for={field <- Enum.take(Interfaces.fields(form), 2)}
              class="h-3 truncate rounded-sm border bg-background px-1 text-2xs leading-none text-muted-foreground/60"
            >
              <span class="sr-only">{field.label}</span>
            </div>
            <div class="h-3 rounded-sm bg-primary" />
          </:picture>
          <:actions>
            <.button
              variant="ghost-muted"
              size="icon-sm"
              phx-click="request_confirm"
              phx-value-action="delete_form"
              phx-value-id={form.id}
              phx-value-name={form.title}
              title="Delete"
              aria-label="Delete"
              class="hover:text-destructive"
            >
              <.icon name="hero-trash" class="size-4" />
            </.button>
          </:actions>
        </.interface_card>
      </div>

      <.confirm_dialog
        :if={@confirm}
        title={@confirm.title}
        description={@confirm.description}
        variant={@confirm.variant}
        confirm_label={@confirm.confirm_label}
        on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
      />
    </.page>
    """
  end

  attr :starters, :list, required: true
  attr :flows, :list, required: true
  attr :search, :string, required: true

  defp start_points(assigns) do
    ~H"""
    <div class="mx-auto max-w-3xl space-y-10 py-6" data-role="form-start-points">
      <section>
        <h2 class="text-2xl font-semibold tracking-tight">Ask people, and a flow does the rest</h2>
        <p class="mt-2 max-w-xl text-sm text-muted-foreground">
          Share a link. Each answer starts a flow. These ones come ready, with a table that keeps
          the answers:
        </p>
        <div class="mt-6 grid gap-3 sm:grid-cols-2">
          <button
            :for={starter <- @starters}
            type="button"
            phx-click="start_from"
            phx-value-id={starter.id}
            data-starter={starter.id}
            class="group flex items-center gap-4 rounded-lg border bg-card p-4 text-left transition-colors hover:border-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
          >
            <.icon_badge icon={starter.icon} color={starter.color} size="md" />
            <span class="min-w-0 flex-1">
              <span class="block text-sm font-semibold">{starter.name}</span>
              <span class="block text-muted-caption">{starter.description}</span>
            </span>
            <.icon
              name="hero-plus-mini"
              class="size-4 shrink-0 text-muted-foreground group-hover:text-foreground"
            />
          </button>
        </div>
      </section>

      <section :if={@flows != []}>
        <.section_heading icon="hero-arrow-path" icon_class="size-4 text-accent-violet">
          Or from a flow that you have
        </.section_heading>
        <p class="mb-3 mt-1 text-muted-caption">
          The form asks for the fields of its Start step.
        </p>
        <.item_picker
          id="form-flow"
          items={@flows}
          search={@search}
          placeholder="Search flows"
          icon="hero-arrow-path"
          color="accent-violet"
          on_search="search_flows"
          on_pick="pick_flow"
        />
      </section>
    </div>
    """
  end

  defp created(socket, {:ok, form}),
    do: {:noreply, push_navigate(socket, to: "#{socket.assigns.base}/#{form.id}")}

  defp created(socket, {:error, _reason}),
    do: {:noreply, put_flash(socket, :error, "The form could not be created.")}

  defp load(socket) do
    forms = Interfaces.list(socket.assigns.current_scope.project.id, "form")
    assign(socket, forms: forms, counts: Interfaces.answer_counts(forms, @days))
  end
end

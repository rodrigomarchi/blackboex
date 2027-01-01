defmodule BlackboexWeb.StartLive do
  @moduledoc """
  How to start a new thing of any kind. First the ways to start (`BlackboexWeb.Starters`), and
  then its name. The kind is the live action.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.StartPoints
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.SectionHeading

  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.Projects
  alias BlackboexWeb.Areas
  alias BlackboexWeb.Starters
  alias BlackboexWeb.Things

  @impl true
  def mount(params, _session, %{assigns: %{live_action: kind, current_scope: scope}} = socket) do
    area = Areas.get(kind)

    socket =
      assign(socket,
        page_title: "New #{area.one}",
        kind: kind,
        area: area,
        base: Areas.path(area, scope),
        starter: params["from"] && Starters.get(kind, params["from"]),
        error: nil,
        search: "",
        flows:
          if(kind in [:forms, :chats], do: Flows.list_for_project(scope.project.id), else: [])
      )

    cond do
      not Things.allowed(kind, scope).create -> {:ok, back(socket, "Not authorized.")}
      params["from"] && !socket.assigns.starter -> {:ok, back(socket, "It is not here any more.")}
      true -> {:ok, socket}
    end
  end

  @impl true
  def handle_event("create", %{"name" => name}, socket) do
    %{kind: kind, starter: starter} = socket.assigns

    allowed(socket, :create, fn scope ->
      created(socket, Starters.create(kind, scope, starter.id, String.trim(name)))
    end)
  end

  def handle_event("search_flows", %{"search" => search}, socket),
    do: {:noreply, assign(socket, search: search)}

  def handle_event("pick_flow", %{"id" => id}, %{assigns: %{kind: kind}} = socket)
      when kind in [:forms, :chats] do
    allowed(socket, :update, fn _scope ->
      case Enum.find(socket.assigns.flows, &(&1.id == id)) do
        nil -> {:noreply, put_flash(socket, :error, "Flow not found.")}
        flow -> created(socket, Interfaces.create(flow, interface_kind(kind)))
      end
    end)
  end

  @impl true
  def render(%{starter: nil} = assigns) do
    ~H"""
    <.page_header title={@page_title} back_path={@base} back_label={@area.title} />
    <.page>
      <.start_points kind={@kind} path={"#{@base}/new"}>
        <section :if={@flows != []}>
          <.section_heading icon="hero-arrow-path" icon_class="size-4 text-accent-violet">
            Or from a flow that you have
          </.section_heading>
          <p class="mb-3 mt-1 text-muted-caption">{from_flow(@kind)}</p>
          <.item_picker
            id="start-flow"
            items={@flows}
            search={@search}
            placeholder="Search flows"
            icon="hero-arrow-path"
            color="accent-violet"
            on_search="search_flows"
            on_pick="pick_flow"
          />
        </section>
      </.start_points>
    </.page>
    """
  end

  def render(assigns) do
    ~H"""
    <.page_header
      title={@page_title}
      back_path={"#{@base}/new"}
      back_label="Other ways to start"
    />
    <.page>
      <form
        id="start-form"
        phx-submit="create"
        class="mx-auto max-w-lg overflow-hidden rounded-xl border bg-card"
      >
        <div class="flex items-center gap-4 border-b bg-muted/20 p-5">
          <.icon_badge icon={@starter.icon} color={@starter.color} size="md" />
          <div class="min-w-0">
            <h2 class="text-sm font-semibold">{@starter.name}</h2>
            <p class="text-muted-caption">{@starter.about}</p>
          </div>
        </div>
        <div class="space-y-5 p-5">
          <div>
            <.field_label for="start-name">Name</.field_label>
            <.inline_input
              id="start-name"
              name="name"
              value={@starter.name}
              autocomplete="off"
              maxlength="120"
              required
              phx-mounted={JS.focus()}
            />
            <p :if={@error} class="mt-1.5 text-xs text-destructive" role="alert">{@error}</p>
          </div>
          <ul :if={makes(@kind) != []} class="space-y-2 text-sm text-muted-foreground">
            <li :for={{icon, color, text} <- makes(@kind)} class="flex items-center gap-2.5">
              <.icon name={icon} class={"size-4 shrink-0 #{color}"} /> {text}
            </li>
          </ul>
          <.button type="submit" variant="primary" class="w-full" phx-disable-with="Creating...">
            Create {@area.one}
          </.button>
        </div>
      </form>
    </.page>
    """
  end

  defp makes(:forms) do
    [
      {"hero-clipboard-document-list", "text-accent-rose", "The form, with a link to share"},
      {"hero-arrow-path", "text-accent-violet", "A flow that runs with each answer"},
      {"hero-table-cells", "text-accent-teal", "The table or the documents that it needs"}
    ]
  end

  defp makes(:chats) do
    [
      {"hero-chat-bubble-left-right", "text-accent-violet", "The chat, with a link to share"},
      {"hero-arrow-path", "text-accent-violet", "A flow that writes each reply"},
      {"hero-table-cells", "text-accent-teal", "The table or the documents that it needs"}
    ]
  end

  defp makes(_only_itself), do: []

  defp from_flow(:forms), do: "The form asks for the fields of its Start step."
  defp from_flow(:chats), do: "The Start step gets the text of the person in message."

  defp interface_kind(:forms), do: "form"
  defp interface_kind(:chats), do: "chat"

  # The roles are read again: the page can be open for hours
  defp allowed(socket, verb, fun) do
    scope = Projects.refresh(socket.assigns.current_scope)

    if Things.can?(socket.assigns.kind, verb, scope),
      do: fun.(scope),
      else: {:noreply, put_flash(socket, :error, "Not authorized.")}
  end

  defp created(socket, {:ok, thing}),
    do: {:noreply, push_navigate(socket, to: "#{socket.assigns.base}/#{thing.id}")}

  defp created(socket, {:error, %Ecto.Changeset{} = changeset}),
    do: {:noreply, assign(socket, error: format_changeset_errors(changeset))}

  defp created(socket, {:error, _reason}),
    do: {:noreply, put_flash(socket, :error, "It could not be created.")}

  defp back(socket, message),
    do: socket |> put_flash(:error, message) |> push_navigate(to: socket.assigns.base)
end

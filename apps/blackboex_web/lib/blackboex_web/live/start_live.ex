defmodule BlackboexWeb.StartLive do
  @moduledoc """
  How to start a new thing of any kind. First the ways to start (`BlackboexWeb.Starters`), and
  then its name. The kind is the live action.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.IconBadge
  import BlackboexWeb.Components.Shared.ItemPicker
  import BlackboexWeb.Components.Shared.LlmNotConfiguredBanner
  import BlackboexWeb.Components.Shared.Pictures
  import BlackboexWeb.Components.Shared.StartPoints
  import BlackboexWeb.Components.Shared.ThingCard, only: [preview_area: 1]
  import BlackboexWeb.Components.UI.FieldLabel
  import BlackboexWeb.Components.UI.InlineInput
  import BlackboexWeb.Components.UI.InlineTextarea
  import BlackboexWeb.Components.UI.SectionHeading

  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.LLM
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
        starter: starter(kind, params["from"]),
        parent: kind == :pages && params["parent"] && Things.get(:pages, scope, params["parent"]),
        category: nil,
        error: nil,
        name: nil,
        text: "",
        search: "",
        flows: flows(kind, scope.project)
      )

    cond do
      not Things.allowed(kind, scope).create -> {:ok, back(socket, not_authorized())}
      params["from"] && !socket.assigns.starter -> {:ok, back(socket, "It is not here any more.")}
      true -> {:ok, socket}
    end
  end

  @impl true
  def handle_params(params, _uri, socket),
    do: {:noreply, assign(socket, category: params["category"])}

  @impl true
  def handle_event("create", %{"name" => name} = params, socket) do
    %{kind: kind, starter: starter, parent: parent} = socket.assigns

    answers = %{
      name: String.trim(name),
      text: String.trim(params["text"] || ""),
      parent_id: parent && parent.id
    }

    socket = assign(socket, error: nil, name: answers.name, text: answers.text)
    allowed(socket, :create, &created(socket, Starters.create(kind, &1, starter, answers)))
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
      <.start_points kind={@kind} base={@base} category={@category} params={inside(@parent)} all>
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
      title={if @parent, do: "New page inside #{@parent.title}", else: @page_title}
      back_path={if one_way?(@kind), do: @base, else: with_params("#{@base}/new", inside(@parent))}
      back_label={if one_way?(@kind), do: @area.title, else: "Other ways to start"}
    />
    <.page>
      <div
        :if={@starter[:ask] && !LLM.configured?(@current_scope.project.id)}
        class="mx-auto mb-4 max-w-lg"
      >
        <.llm_not_configured_banner project_url={
          project_path(@current_scope, "/settings/integrations")
        } />
      </div>
      <form
        id="start-form"
        phx-submit="create"
        class="mx-auto max-w-lg overflow-hidden rounded-xl border bg-card"
      >
        <.preview_area :if={picture?(@kind, @starter)} color={@area.color}>
          <.starter_picture kind={@kind} starter={@starter} />
        </.preview_area>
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
              value={@name || suggestion(@starter)}
              placeholder={"What is this #{@area.one} about?"}
              autocomplete="off"
              maxlength="120"
              required
              phx-mounted={JS.focus()}
            />
          </div>
          <div :if={@starter[:ask]}>
            <.field_label for="start-text">What should it do?</.field_label>
            <.inline_textarea
              id="start-text"
              name="text"
              value={@text}
              placeholder={@starter.ask}
              rows="5"
              maxlength="5000"
              required
            />
          </div>
          <p :if={@error} class="text-xs text-destructive" role="alert">{@error}</p>
          <ul :if={makes(@kind, @starter) != []} class="space-y-2 text-sm text-muted-foreground">
            <li :for={{icon, color, text} <- makes(@kind, @starter)} class="flex items-center gap-2.5">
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

  attr :kind, :atom, required: true
  attr :starter, :map, required: true

  defp starter_picture(%{kind: :flows} = assigns),
    do: ~H"<.flow_picture definition={@starter.definition} />"

  defp starter_picture(%{kind: :apis} = assigns),
    do: ~H"<.api_picture method={@starter.method} response={@starter.example_response} />"

  defp starter_picture(%{kind: :playgrounds} = assigns),
    do: ~H"<.code_picture code={@starter.code} />"

  defp starter_picture(%{kind: :pages} = assigns),
    do: ~H"<.page_picture content={@starter.content} />"

  defp picture?(kind, starter) when kind in [:flows, :apis, :playgrounds],
    do: is_map_key(starter, :category)

  defp picture?(:pages, starter), do: is_map_key(starter, :content)
  defp picture?(_kind, _starter), do: false

  # From nothing, only the person knows its name
  defp suggestion(%{id: id}) when id in ~w(blank describe), do: nil
  defp suggestion(starter), do: starter.name

  # With only one way to start, there is nothing to choose
  defp starter(kind, nil) do
    case Starters.all(kind) do
      [only] -> only
      _many -> nil
    end
  end

  defp starter(kind, id), do: Starters.get(kind, id)

  defp one_way?(kind), do: match?([_only], Starters.all(kind))

  defp inside(nil), do: []
  defp inside(false), do: []
  defp inside(parent), do: [parent: parent.id]

  defp makes(:forms, starter) do
    [
      {"hero-clipboard-document-list", "text-accent-rose", "The form, with a link to share"},
      {"hero-arrow-path", "text-accent-violet", "A flow that runs with each answer"}
      | data_of(starter)
    ]
  end

  defp makes(:chats, starter) do
    [
      {"hero-chat-bubble-left-right", "text-accent-violet", "The chat, with a link to share"},
      {"hero-arrow-path", "text-accent-violet", "A flow that writes each reply"}
      | data_of(starter)
    ]
  end

  defp makes(:flows, %{needs: %{}}) do
    [
      {"hero-arrow-path", "text-accent-violet", "The flow, ready to change"},
      {"hero-table-cells", "text-accent-teal", "The flows, tables and documents that it uses"}
    ]
  end

  defp makes(:apis, %{category: _ready}) do
    [
      {"hero-code-bracket", "text-accent-blue", "The code, with the tests and the documentation"},
      {"hero-eye-slash", "text-muted-foreground", "Nobody can call it until you publish it"}
    ]
  end

  defp makes(:projects, _starter) do
    [
      {"hero-squares-plus", "text-primary", "A place for flows, APIs, pages and data"},
      {"hero-user-group", "text-accent-violet", "You choose who else enters, in its settings"}
    ]
  end

  defp makes(_kind, _only_itself), do: []

  defp data_of(%{table: _table}),
    do: [{"hero-table-cells", "text-accent-teal", "The table that it uses"}]

  defp data_of(%{documents: _documents}),
    do: [{"hero-book-open", "text-accent-teal", "The documents that it searches"}]

  defp data_of(_only_the_model), do: []

  defp from_flow(:forms), do: "The form asks for the fields of its Start step."

  defp from_flow(:chats),
    do:
      "Here are the ones that can answer: their Start step requires no field, or only the text of the person, in message."

  defp flows(:forms, project), do: Flows.list_for_project(project.id)

  # A chat of another flow could never be published
  defp flows(:chats, project),
    do: project.id |> Flows.list_for_project() |> Enum.reject(&Interfaces.chat_problem/1)

  defp flows(_kind, _project), do: []

  defp interface_kind(:forms), do: "form"
  defp interface_kind(:chats), do: "chat"

  # The roles are read again: the page can be open for hours
  defp allowed(socket, verb, fun) do
    scope = Projects.refresh(socket.assigns.current_scope)

    if Things.can?(socket.assigns.kind, verb, scope),
      do: fun.(scope),
      else: {:noreply, put_flash(socket, :error, not_authorized())}
  end

  defp created(%{assigns: %{kind: kind, base: base}} = socket, {:ok, thing}),
    do: {:noreply, push_navigate(socket, to: Things.path(kind, base, thing))}

  defp created(socket, {:error, %Ecto.Changeset{} = changeset}),
    do: {:noreply, assign(socket, error: format_changeset_errors(changeset))}

  # What the starter needs does not fit in the project, or AI did not start
  defp created(socket, {:error, message}) when is_binary(message),
    do: {:noreply, assign(socket, error: message)}

  defp created(socket, {:error, _reason}),
    do: {:noreply, put_flash(socket, :error, "It could not be created.")}

  defp back(socket, message),
    do: socket |> put_flash(:error, message) |> push_navigate(to: socket.assigns.base)
end

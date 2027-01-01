defmodule BlackboexWeb.FlowLive.Quality do
  @moduledoc """
  The tests of quality of a flow: its cases, the score of a run, and what changed since the run
  before. `run` and `case` in the URL say what is open.
  """
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.FlowEditor.Quality
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.HowTo
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.Components.UI.InlineSelect

  alias Blackboex.Flows
  alias Blackboex.LLM
  alias Blackboex.Quality
  alias BlackboexWeb.FlowLive.QualityHelpers

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    scope = socket.assigns.current_scope

    case QualityHelpers.find_flow(scope, id) do
      nil ->
        {:ok,
         socket
         |> put_flash(:error, "Flow not found.")
         |> push_navigate(to: project_path(scope, "/flows"))}

      flow ->
        if connected?(socket), do: Quality.subscribe(flow.id)
        versions = Flows.list_versions(flow)

        {:ok,
         assign(socket,
           page_title: "Quality of #{flow.name}",
           flow: flow,
           flow_path: project_path(scope, "/flows/#{flow.id}"),
           path: project_path(scope, "/flows/#{flow.id}/quality"),
           integrations_path: project_path(scope, "/settings/integrations"),
           names: QualityHelpers.names(flow),
           versions: versions,
           version: List.first(versions) && hd(versions).number,
           configured?: LLM.configured?(scope.project.id),
           run_id: nil,
           open: nil
         )}
    end
  end

  @impl true
  def handle_params(params, _uri, %{assigns: %{flow: _flow}} = socket),
    do: {:noreply, socket |> assign(run_id: params["run"], open: params["case"]) |> load()}

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_info(:quality_changed, socket), do: {:noreply, load(socket)}

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("version", %{"version" => number}, socket) do
    version = Enum.find(socket.assigns.versions, &(to_string(&1.number) == number))
    {:noreply, assign(socket, version: (version && version.number) || socket.assigns.version)}
  end

  def handle_event("run", _params, socket) do
    %{flow: flow, version: version, current_scope: scope, path: path} = socket.assigns

    case Quality.start_run(flow, version, scope.user.id) do
      {:ok, run} -> {:noreply, push_patch(socket, to: "#{path}?run=#{run.id}")}
      {:error, :running} -> {:noreply, put_flash(socket, :error, "It is already running.")}
      {:error, _reason} -> {:noreply, put_flash(socket, :error, "There is nothing to run.")}
    end
  end

  # ── Data ─────────────────────────────────────────────────────

  defp load(%{assigns: %{flow: flow, run_id: run_id}} = socket) do
    runs = Quality.list_runs(flow)
    run = Enum.find(runs, List.first(runs), &(&1.id == run_id))
    run = run && Quality.load_results(run)
    before = run && Quality.run_before(run)

    assign(socket,
      cases: Quality.list_cases(flow),
      runs: runs,
      run: run,
      before: before,
      results: if(run, do: Map.new(run.results, &{&1.case_id, &1}), else: %{}),
      changes: if(run, do: Quality.changes(run, before), else: %{}),
      running?: Enum.any?(runs, &(&1.status == :running))
    )
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :needs_ai?, needs_ai?(assigns))

    ~H"""
    <.page_header
      title={"Quality of #{@flow.name}"}
      back_path={"#{@flow_path}/edit"}
      back_label="Back to the flow"
    >
      <:actions>
        <.button
          :if={@cases != []}
          variant="outline"
          size="sm"
          navigate={"#{@path}/new"}
          disabled={length(@cases) >= Quality.max_cases()}
        >
          <.icon name="hero-plus" class="mr-1.5 size-4 text-accent-emerald" /> New case
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <div class="mx-auto max-w-4xl space-y-6">
        <%= if @cases == [] do %>
          <.nothing path={@path} flow_path={@flow_path} />
        <% else %>
          <.quality_score :if={@run} run={@run} runs={@runs} changes={@changes} path={@path} />
          <.outcome
            :if={@needs_ai? and not @configured?}
            tone="warning"
            icon="hero-sparkles"
            title="These tests need an AI"
          >
            <p>The flow or its checks ask a model, and this project has no AI integration.</p>
            <:actions>
              <.button variant="outline" size="compact" navigate={@integrations_path}>
                Connect an AI
              </.button>
            </:actions>
          </.outcome>

          <div class="flex flex-wrap items-center gap-3">
            <.hint class="flex-1" icon="hero-shield-check-mini">
              Only the AI is really called. Requests, tables, people and other flows give the answers
              that are in each case.
            </.hint>
            <form id="run-version" phx-change="version">
              <.inline_select
                name="version"
                value={@version}
                options={version_options(@versions)}
                aria-label="Version of the flow"
                class="text-sm"
              />
            </form>
            <.button
              variant="primary"
              phx-click="run"
              disabled={@running? or @version == nil}
              data-testid="quality-run"
            >
              <.icon
                name={if @running?, do: "hero-arrow-path", else: "hero-play"}
                class={["mr-1.5 size-4", @running? && "animate-spin"]}
              />
              {if @running?, do: "Running...", else: "Run #{cases(length(@cases))}"}
            </.button>
          </div>

          <.panel variant="divided" padding="none" data-role="quality-cases">
            <.case_row
              :for={test_case <- @cases}
              case={test_case}
              result={@results[test_case.id]}
              before={@before && Enum.find(@before.results, &(&1.case_id == test_case.id))}
              change={@changes[test_case.id]}
              open?={@open == test_case.id}
              {Map.take(assigns, [:run, :path, :flow_path, :names])}
            />
          </.panel>
        <% end %>
      </div>
    </.page>
    """
  end

  attr :case, :map, required: true
  attr :result, :map, required: true
  attr :before, :map, required: true
  attr :change, :atom, required: true
  attr :open?, :boolean, required: true
  attr :run, :map, required: true
  attr :path, :string, required: true
  attr :flow_path, :string, required: true
  attr :names, :map, required: true

  defp case_row(assigns) do
    result = assigns.result

    assigns =
      assign(assigns,
        status: if(result, do: result.status, else: :nothing),
        edited?: result != nil and DateTime.after?(assigns.case.updated_at, result.inserted_at)
      )

    ~H"""
    <div id={"case-#{@case.id}"} data-role="quality-case" data-name={@case.name}>
      <.link
        patch={here(@path, @run, if(@open?, do: nil, else: @case.id))}
        class="flex items-center gap-3 px-4 py-3 hover:bg-muted/30"
        aria-expanded={to_string(@open?)}
      >
        <.quality_status status={@status} />
        <span class="min-w-0 flex-1 truncate text-sm font-medium">{@case.name}</span>
        <span :if={@edited?} class="text-2xs text-muted-foreground">Edited after this run</span>
        <.quality_change change={@change} />
        <.check_icons kinds={Enum.map(@case.checks, & &1.kind)} />
        <.icon
          name={if @open?, do: "hero-chevron-down-mini", else: "hero-chevron-right-mini"}
          class="size-4 text-muted-foreground/50"
        />
      </.link>

      <div :if={@open?} class="space-y-4 border-t bg-muted/10 p-4" data-role="case-detail">
        <.outcome
          :if={@status == :error}
          tone="warning"
          icon="hero-exclamation-triangle"
          title="There was no answer to check"
        >
          <p>{@result.error}</p>
        </.outcome>
        <div class="grid gap-4 lg:grid-cols-2">
          <.part title="It receives" icon="hero-arrow-down-on-square" color="text-accent-blue">
            <.data_view data={@case.input} />
          </.part>
          <.part
            :if={@result && @result.output != nil}
            title="It answered"
            icon="hero-arrow-up-on-square"
            color="text-accent-emerald"
          >
            <.data_view data={@result.output} />
          </.part>
          <.part
            :if={@before && @before.output != nil && @before.output != (@result && @result.output)}
            title="The run before answered"
            icon="hero-clock"
            color="text-accent-sky"
          >
            <.data_view data={@before.output} />
          </.part>
        </div>
        <.part title="A good answer" icon="hero-check-badge" color="text-accent-violet">
          <.check_list
            checks={if @result && !@edited?, do: @result.checks, else: @case.checks}
            names={@names}
          />
        </.part>
        <div class="flex flex-wrap gap-2">
          <.button variant="outline" size="compact" navigate={"#{@path}/#{@case.id}"}>
            <.icon name="hero-pencil-square" class="mr-1.5 size-3.5 text-accent-amber" /> Edit
          </.button>
          <.button
            :if={@result && @result.execution_id}
            variant="outline"
            size="compact"
            navigate={"#{@flow_path}/edit?execution=#{@result.execution_id}"}
          >
            <.icon name="hero-map" class="mr-1.5 size-3.5 text-accent-sky" /> See each step
          </.button>
        </div>
      </div>
    </div>
    """
  end

  attr :title, :string, required: true
  attr :icon, :string, required: true
  attr :color, :string, required: true
  slot :inner_block, required: true

  defp part(assigns) do
    ~H"""
    <section class="min-w-0 space-y-2">
      <h3 class="flex items-center gap-1.5 text-xs font-medium text-muted-foreground">
        <.icon name={@icon} class={"size-3.5 #{@color}"} /> {@title}
      </h3>
      {render_slot(@inner_block)}
    </section>
    """
  end

  attr :path, :string, required: true
  attr :flow_path, :string, required: true

  defp nothing(assigns) do
    ~H"""
    <.empty_state
      icon="hero-check-badge"
      icon_class="text-accent-violet"
      title="Know if a change made the answers better"
      description="Write what the flow receives and what a good answer has. Then try all of it again on each version."
    >
      <:actions>
        <.button variant="primary" navigate={"#{@path}/new"} data-testid="quality-first-case">
          <.icon name="hero-plus" class="mr-1.5 size-4" /> Write the first case
        </.button>
        <.button variant="outline" navigate={"#{@flow_path}/edit?history=all"}>
          <.icon name="hero-clock" class="mr-1.5 size-4 text-accent-sky" /> Take one from the history
        </.button>
      </:actions>
    </.empty_state>
    <div class="grid gap-4 sm:grid-cols-3">
      <.how_to icon="hero-clock" color="accent-sky" title="From what happened">
        Open a run in the history and choose Make a test. It has the input and what each service
        answered.
      </.how_to>
      <.how_to icon="hero-sparkles" color="accent-violet" title="Rules or an AI">
        A rule finds a text, a number or a step. For the tone or the meaning, an AI says yes or no,
        and why.
      </.how_to>
      <.how_to icon="hero-shield-check" color="accent-emerald" title="Nothing really happens">
        No request, no e-mail, no row and nobody to ask. Only the AI of the flow works.
      </.how_to>
    </div>
    """
  end

  defp needs_ai?(%{cases: cases, flow: flow}) do
    Enum.any?(cases, fn test_case -> Enum.any?(test_case.checks, &(&1.kind == "ai")) end) or
      Enum.any?(flow.definition["nodes"] || [], &(&1["type"] == "ai"))
  end

  defp here(path, run, case_id) do
    query = for {key, value} <- [run: run && run.id, case: case_id], value, do: {key, value}
    if query == [], do: path, else: "#{path}?#{URI.encode_query(query)}"
  end

  defp version_options([newest | older]),
    do: [
      {"Version #{newest.number} (now)", newest.number}
      | Enum.map(older, &{"Version #{&1.number}", &1.number})
    ]

  defp version_options([]), do: []

  defp cases(1), do: "1 case"
  defp cases(count), do: "#{count} cases"
end

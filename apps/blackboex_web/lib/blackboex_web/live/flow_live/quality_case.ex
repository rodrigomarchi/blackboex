defmodule BlackboexWeb.FlowLive.QualityCase do
  @moduledoc """
  Writes a case of quality: what the flow receives, what a good answer has, and what the outside
  answers. With `execution` in the URL, it starts from what happened in that run.
  """
  use BlackboexWeb, :live_view

  on_mount BlackboexWeb.FlowInput

  import BlackboexWeb.Components.FlowEditor.InputFields
  import BlackboexWeb.Components.FlowEditor.Quality
  import BlackboexWeb.Components.FlowEditor.StepList, only: [step_icon: 1]
  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.CodeEditorField
  import BlackboexWeb.Components.Shared.DataView
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Outcome
  import BlackboexWeb.Components.Shared.Panel

  alias Blackboex.FlowExecutions
  alias Blackboex.FlowExecutor
  alias Blackboex.Quality
  alias Blackboex.Quality.TestCase
  alias BlackboexWeb.FlowInput
  alias BlackboexWeb.FlowLive.QualityHelpers

  @impl true
  def mount(%{"id" => id} = params, _session, socket) do
    scope = socket.assigns.current_scope

    with %{} = flow <- QualityHelpers.find_flow(scope, id),
         {%TestCase{} = test_case, execution} <- find_case(flow, params) do
      {:ok,
       socket
       |> FlowInput.open(flow, if(test_case.id || execution, do: test_case.input))
       |> assign(
         page_title: if(test_case.id, do: test_case.name, else: "New case"),
         flow: flow,
         case: test_case,
         execution: execution,
         path: project_path(scope, "/flows/#{flow.id}/quality"),
         steps: QualityHelpers.steps(flow),
         answer_fields: QualityHelpers.answer_fields(flow),
         outside: outside(flow),
         name: test_case.name || "",
         checks: Enum.map(test_case.checks, &check_params/1),
         json: json(test_case),
         json_errors: %{},
         errors: %{},
         confirm_delete?: false
       )}
    else
      _missing ->
        {:ok,
         socket
         |> put_flash(:error, "Not found.")
         |> push_navigate(to: project_path(scope, "/flows"))}
    end
  end

  defp find_case(flow, %{"case_id" => id}) do
    with %TestCase{} = test_case <- Quality.get_case(flow, id), do: {test_case, nil}
  end

  defp find_case(flow, %{"execution" => id}) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %{} = execution <- FlowExecutions.get_execution_for_flow(flow.id, id),
         do: {Quality.case_from(execution, flow), execution}
  end

  defp find_case(_flow, _params), do: {%TestCase{}, nil}

  # A tool can be in many steps, and each one has its answer
  defp outside(flow), do: FlowExecutor.outside(flow)

  defp check_params(check),
    do: %{"kind" => check.kind, "field" => check.field || "", "value" => check.value}

  # Every JSON of the page as text: the webhook and each answer by its key
  defp json(test_case) do
    answers = Map.new(test_case.answers, fn {key, value} -> {"answer:" <> key, value} end)

    request = if test_case.request, do: %{"request" => test_case.request}, else: %{}

    Map.new(Map.merge(request, answers), fn {key, value} ->
      {key, Jason.encode!(value, pretty: true)}
    end)
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("change", params, socket),
    do: {:noreply, socket |> FlowInput.change(params) |> read(params) |> assign(errors: %{})}

  def handle_event("add_check", %{"kind" => kind}, socket) do
    value = if kind == "ran", do: first_step(socket), else: ""
    check = %{"kind" => kind, "field" => "", "value" => value}
    {:noreply, assign(socket, checks: socket.assigns.checks ++ [check], errors: %{})}
  end

  def handle_event("remove_check", %{"index" => index}, socket) do
    checks = List.delete_at(socket.assigns.checks, String.to_integer(index))
    {:noreply, assign(socket, checks: checks, errors: %{})}
  end

  def handle_event("json", %{"field" => key, "value" => text}, socket) when is_binary(text) do
    %{json: json, json_errors: errors} = socket.assigns

    if is_map_key(json, key),
      do:
        {:noreply,
         assign(socket, json: %{json | key => text}, json_errors: Map.delete(errors, key))},
      else: {:noreply, socket}
  end

  def handle_event("write_answer", %{"key" => key}, socket) do
    case Enum.find(socket.assigns.outside, &(&1.key == key)) do
      nil ->
        {:noreply, socket}

      %{type: type} ->
        text = Jason.encode!(example(type), pretty: true)
        {:noreply, update(socket, :json, &Map.put(&1, "answer:" <> key, text))}
    end
  end

  def handle_event("remove_answer", %{"key" => key}, socket),
    do: {:noreply, update(socket, :json, &Map.delete(&1, "answer:" <> key))}

  def handle_event("decision", %{"field" => key, "value" => status}, socket)
      when status in ~w(approved rejected) do
    text = Jason.encode!(%{"status" => status})
    {:noreply, update(socket, :json, &Map.put(&1, key, text))}
  end

  def handle_event("save", params, socket) do
    socket = read(socket, params)
    %{json: json, name: name, checks: checks} = socket.assigns
    {values, errors} = decode(json)

    attrs = %{
      "name" => name,
      "checks" => checks,
      "request" => values["request"],
      "answers" => for({"answer:" <> key, value} <- values, into: %{}, do: {key, value})
    }

    # All that is wrong shows at the same time
    save = fn input ->
      if errors == %{},
        do: save(socket.assigns, Map.put(attrs, "input", input)),
        else: {:error, :json}
    end

    case FlowInput.read(socket, params, save) do
      {:ok, saved} ->
        {:noreply, push_navigate(socket, to: "#{socket.assigns.path}?case=#{saved.id}")}

      {:wrong, socket} ->
        {:noreply, assign(socket, json_errors: errors)}

      {:error, :json} ->
        {:noreply, assign(socket, json_errors: errors)}

      {:error, :too_many} ->
        {:noreply, put_flash(socket, :error, "A flow can have #{Quality.max_cases()} cases.")}

      {:error, changeset} ->
        {:noreply,
         assign(socket, errors: Ecto.Changeset.traverse_errors(changeset, &elem(&1, 0)))}
    end
  end

  def handle_event("ask_delete", _params, socket),
    do: {:noreply, assign(socket, confirm_delete?: true)}

  def handle_event("dismiss_confirm", _params, socket),
    do: {:noreply, assign(socket, confirm_delete?: false)}

  def handle_event("delete", _params, %{assigns: %{case: %{id: id} = test_case}} = socket)
      when id != nil do
    :ok = Quality.delete_case(test_case)
    {:noreply, push_navigate(socket, to: socket.assigns.path)}
  end

  defp read(socket, params) do
    params = params["case"] || %{}

    checks =
      for {check, index} <- Enum.with_index(socket.assigns.checks) do
        changed = Map.merge(check, Map.take(params["checks"]["#{index}"] || %{}, Map.keys(check)))
        fit(check, changed, socket)
      end

    assign(socket, name: params["name"] || socket.assigns.name, checks: checks)
  end

  # The value of a step and the one of a text do not mean the same
  defp fit(before, now, socket) do
    cond do
      step?(before) == step?(now) -> now
      step?(now) -> %{now | "value" => first_step(socket), "field" => ""}
      true -> %{now | "value" => ""}
    end
  end

  defp step?(check), do: check["kind"] in ~w(ran not_ran)

  defp first_step(%{assigns: %{steps: [{_name, key} | _rest]}}), do: key
  defp first_step(_socket), do: ""

  defp decode(json) do
    Enum.reduce(json, {%{}, %{}}, fn {key, text}, {values, errors} ->
      case Jason.decode(text) do
        {:ok, value} -> {Map.put(values, key, value), errors}
        {:error, _reason} -> {values, Map.put(errors, key, "This is not valid JSON.")}
      end
    end)
  end

  defp save(%{case: test_case, flow: flow, current_scope: scope}, attrs) do
    if test_case.id,
      do: Quality.update_case(test_case, attrs),
      else: Quality.create_case(flow, attrs, scope.user.id)
  end

  defp example("http_request"), do: %{"status" => 200, "headers" => %{}, "body" => %{}}
  defp example("approval"), do: %{"status" => "approved"}
  defp example(_type), do: %{}

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title={if @case.id, do: "Edit case", else: "New case"}
      back_path={@path}
      back_label="Back to the cases"
    />
    <.page>
      <div class="mx-auto max-w-3xl space-y-6">
        <.outcome
          :if={@execution}
          icon="hero-clock"
          title="From a run of the history"
          data-role="from-execution"
        >
          <p>
            The input and what each service answered are already here. That time the flow answered:
          </p>
          <.data_view data={@execution.output} />
          <p :if={@execution.error}>{@execution.error}</p>
        </.outcome>

        <form id="case-form" phx-change="change" phx-submit="save" class="space-y-6">
          <.panel variant="divided" padding="none">
            <.form_section title="Case" icon="hero-tag" icon_class="text-accent-amber">
              <.input
                name="case[name]"
                id="case-name"
                value={@name}
                label="Name"
                placeholder="Angry customer with a late order"
                maxlength="200"
                errors={List.wrap(@errors[:name])}
              />
            </.form_section>

            <.form_section
              title="It receives"
              icon="hero-arrow-down-on-square"
              icon_class="text-accent-blue"
            >
              <.input_fields id="case" input={@flow_input} uploads={assigns[:uploads] || %{}} />
              <div :if={@json["request"]} class="mt-4 space-y-2">
                <.hint>
                  The headers and the query of the webhook, in
                  <code class="font-mono">state["request"]</code>
                </.hint>
                <.json_field key="request" json={@json} errors={@json_errors} height="120px" />
              </div>
            </.form_section>

            <.form_section
              title="A good answer"
              icon="hero-check-badge"
              icon_class="text-accent-violet"
            >
              <datalist id="answer-fields">
                <option :for={field <- @answer_fields} value={field} />
              </datalist>
              <div class="space-y-3">
                <div :if={@checks != []} class="divide-y rounded-lg border">
                  <.check_fields
                    :for={{check, index} <- Enum.with_index(@checks)}
                    index={index}
                    check={check}
                    steps={@steps}
                    error={check_error(@errors, index)}
                  />
                </div>
                <.add_check />
                <.hint :if={is_binary(List.first(@errors[:checks] || []))} tone="error">
                  Say what a good answer has.
                </.hint>
              </div>
            </.form_section>

            <.form_section
              :if={@outside != []}
              title="Outside"
              icon="hero-globe-alt"
              icon_class="text-accent-orange"
            >
              <.hint class="mb-3">
                A test never calls these. Each one gives the answer that you write here.
              </.hint>
              <div class="space-y-3">
                <.answer
                  :for={item <- @outside}
                  item={item}
                  json={@json}
                  errors={@json_errors}
                />
              </div>
            </.form_section>
          </.panel>

          <div class="flex items-center gap-2">
            <.button
              :if={@case.id}
              type="button"
              variant="outline-destructive"
              phx-click="ask_delete"
              data-testid="case-delete"
            >
              <.icon name="hero-trash" class="mr-1.5 size-4" /> Delete
            </.button>
            <div class="flex-1" />
            <.button type="button" variant="outline" navigate={@path}>Cancel</.button>
            <.button type="submit" variant="primary" data-testid="case-save">
              <.icon name="hero-check" class="mr-1.5 size-4" /> Save the case
            </.button>
          </div>
        </form>
      </div>
    </.page>
    <.confirm_dialog
      :if={@confirm_delete?}
      title="Delete this case?"
      description="Its results in the runs go away too."
      variant={:danger}
      confirm_label="Delete"
      on_confirm={JS.push("delete")}
    />
    """
  end

  attr :key, :string, required: true
  attr :json, :map, required: true
  attr :errors, :map, required: true
  attr :height, :string, required: true

  defp json_field(assigns) do
    ~H"""
    <.code_editor_field
      id={"json-#{String.replace(@key, ~r/[^\w-]/, "-")}"}
      value={@json[@key]}
      readonly={false}
      event="json"
      field={@key}
      height={@height}
      class="w-full rounded-lg"
    />
    <.hint :if={@errors[@key]} tone="error" class="mt-1">{@errors[@key]}</.hint>
    """
  end

  attr :item, :map, required: true
  attr :json, :map, required: true
  attr :errors, :map, required: true

  defp answer(assigns) do
    assigns = assign(assigns, :key, "answer:" <> assigns.item.key)

    ~H"""
    <div class="rounded-lg border" data-role="outside" data-key={@item.key}>
      <div class="flex items-center gap-2.5 px-3 py-2">
        <.step_icon type={icon_type(@item.type)} />
        <span class="min-w-0 flex-1 truncate text-sm font-medium">
          {@item.name}
          <span :if={@item.step} class="font-normal text-muted-foreground">
            · tool of {@item.step}
          </span>
        </span>
        <.button
          :if={!@json[@key]}
          type="button"
          variant="outline"
          size="compact"
          phx-click="write_answer"
          phx-value-key={@item.key}
        >
          <.icon name="hero-pencil-square" class="mr-1.5 size-3.5 text-accent-amber" />
          Write its answer
        </.button>
        <.button
          :if={@json[@key]}
          type="button"
          variant="ghost-muted"
          size="icon-sm"
          phx-click="remove_answer"
          phx-value-key={@item.key}
          title="Remove the answer"
          aria-label={"Remove the answer of #{@item.name}"}
        >
          <.icon name="hero-x-mark" class="size-4" />
        </.button>
      </div>
      <div :if={@json[@key]} class="border-t p-3">
        <.choice_tiles
          :if={@item.type == "approval"}
          options={[
            {"approved", "Approved", "hero-hand-thumb-up"},
            {"rejected", "Rejected", "hero-hand-thumb-down"}
          ]}
          selected={if @json[@key] =~ "approved", do: "approved", else: "rejected"}
          event="decision"
          field={@key}
          label={"Decision of #{@item.name}"}
          cols="2"
        />
        <.json_field
          :if={@item.type != "approval"}
          key={@key}
          json={@json}
          errors={@errors}
          height="140px"
        />
      </div>
    </div>
    """
  end

  # The tools of an AI step look as the step that does the same
  defp icon_type("flow"), do: "sub_flow"
  defp icon_type("api"), do: "http_request"
  defp icon_type(type), do: type

  defp check_error(%{checks: checks}, index) do
    case Enum.at(checks, index) do
      %{} = errors when errors != %{} ->
        if errors[:value] == ["can't be blank"],
          do: "Write a value.",
          else: errors |> Map.values() |> List.flatten() |> Enum.join(", ") |> String.capitalize()

      _none ->
        nil
    end
  end

  defp check_error(_errors, _index), do: nil
end

defmodule BlackboexWeb.ProjectLive.LlmIntegrations do
  @moduledoc """
  LLM integrations of a project: add, edit, test, remove, and choose the active one.

  The form is generic. `Blackboex.LLM.list_providers/0` gives the providers, the credentials
  that each one needs and all the options that ReqLLM accepts for it. Secrets never go back
  to the page or into the assigns: the page only knows which ones are stored.
  """
  use BlackboexWeb, :live_view

  on_mount {BlackboexWeb.Hooks.ConfirmDialog, __MODULE__}

  @behaviour BlackboexWeb.Hooks.ConfirmDialog

  import BlackboexWeb.Components.Badge
  import BlackboexWeb.Components.Shared.SettingsTabs
  import BlackboexWeb.Components.UI.AlertBanner
  import BlackboexWeb.Components.UI.Disclosure

  alias Blackboex.LLM

  @rate_window_ms 60_000
  @test_limit 5
  @write_limit 20

  @textarea "w-full rounded-md border border-input bg-background px-3 py-2 text-xs focus:outline-none focus:ring-2 focus:ring-ring"

  # The model has its own section: these values describe it, they do not go in the request
  @groups [
    generation:
      {"Generation", "How the model writes. An empty field uses the provider's default."},
    provider: {"Provider options", "Features that only this provider has."},
    connection: {"Connection", "Timeouts and retries."},
    model:
      {"Model limits and prices",
       "For a model that the catalog does not know, or with other prices."}
  ]

  @impl true
  def mount(_params, _session, socket) do
    scope = socket.assigns.current_scope

    {:ok,
     socket
     |> assign(:page_title, "LLM Integrations")
     |> assign(:org, scope.organization)
     |> assign(:project, scope.project)
     |> assign(:provider_choices, Enum.map(LLM.list_providers(), &{&1.name, &1.id}))
     |> assign(:tests, %{})
     |> load_integrations()
     |> assign_form(nil)}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header icon="hero-cpu-chip" icon_class="text-accent-violet" title="LLM Integrations" />
    <.page>
      <.settings_tabs active={:integrations} scope={@current_scope} />

      <.alert_banner
        :if={@integrations == []}
        variant="warning"
        icon="hero-exclamation-triangle"
        data-role="llm-empty"
      >
        This project has no LLM integration. AI features stay off until you add one.
      </.alert_banner>

      <.table
        :if={@integrations != []}
        id="llm-integrations"
        rows={@integrations}
        row_id={&"integration-#{&1.id}"}
      >
        <:col :let={integration} label="Name">
          <span class="font-medium" data-provider={integration.provider}>{integration.name}</span>
          <.badge :if={integration.active} class="ml-2">Active</.badge>
          <p class="text-xs text-muted-foreground">
            {integration.provider_name}
            <span :if={integration.base_url}>· {integration.base_url}</span>
          </p>
        </:col>
        <:col :let={integration} label="Model">
          <span class="font-mono text-xs">{integration.model}</span>
          <p :if={integration.options != %{}} class="text-xs text-muted-foreground">
            {count_label(map_size(integration.options))}
          </p>
        </:col>
        <:col :let={integration} label="Key">
          <span class="font-mono text-xs" data-role="masked-key">
            {integration.masked_key || "—"}
          </span>
        </:col>
        <:col :let={integration} label="Connection">
          <div data-role="test-result">
            <p :for={{class, text} <- test_result(@tests[integration.id])} class={class}>{text}</p>
          </div>
        </:col>
        <:action :let={integration}>
          <.button
            :if={!integration.active}
            variant="outline"
            size="sm"
            phx-click="activate"
            phx-value-id={integration.id}
          >
            Use
          </.button>
          <.button
            variant="outline"
            size="sm"
            phx-click="test_connection"
            phx-value-id={integration.id}
            disabled={@tests[integration.id] == :running}
          >
            Test
          </.button>
          <.button variant="outline" size="sm" phx-click="edit" phx-value-id={integration.id}>
            Edit
          </.button>
          <.button
            variant="destructive"
            size="sm"
            phx-click="request_confirm"
            phx-value-action="delete"
            phx-value-id={integration.id}
            phx-value-name={integration.name}
          >
            Remove
          </.button>
        </:action>
      </.table>

      <.form for={@form} id="llm-integration-form" phx-submit="save" class="max-w-3xl space-y-4">
        <h2 class="text-lg font-semibold">
          {if @editing, do: "Edit #{@editing.name}", else: "Add an integration"}
        </h2>

        <.input
          :if={!@editing}
          field={@form[:provider]}
          type="select"
          label="Provider"
          prompt="Choose a provider"
          options={@provider_choices}
          phx-change="select_provider"
          required
        />

        <%= if @provider do %>
          <div class="grid gap-x-4 sm:grid-cols-2">
            <.input
              field={@form[:name]}
              type="text"
              label="Name (optional)"
              placeholder={@provider.name}
              maxlength="100"
            />
            <.input
              field={@form[:model]}
              type="text"
              label="Model"
              list="llm-models"
              autocomplete="off"
              placeholder={example(@models)}
              required
            />
          </div>
          <datalist id="llm-models">
            <option :for={{model, about} <- @models} value={model}>{about}</option>
          </datalist>

          <.credentials
            provider={@provider}
            settings={@settings}
            stored={if @editing, do: @editing.stored_secrets, else: []}
          />

          <.input
            field={@form[:base_url]}
            type="url"
            label={if @provider.base_url_required, do: "Base URL", else: "Base URL (optional)"}
            placeholder={@provider.default_base_url || "https://"}
            required={@provider.base_url_required}
          />

          <.option_group
            :for={{group, options} <- grouped_options(@provider)}
            id={"options-#{(@editing && @editing.id) || @provider.id}-#{group}"}
            group={group}
            options={options}
            values={@options}
          />

          <.link
            :if={@provider.docs_url}
            href={@provider.docs_url}
            target="_blank"
            rel="noopener noreferrer"
            class="text-sm underline"
          >
            {@provider.name} documentation
          </.link>

          <.alert_banner
            :if={@errors != []}
            variant="destructive"
            icon="hero-exclamation-circle"
            data-role="form-errors"
          >
            <p :for={error <- @errors}>{error}</p>
          </.alert_banner>

          <div class="flex gap-2">
            <.button type="submit" variant="primary" size="sm">Save</.button>
            <.button type="button" variant="outline" size="sm" phx-click="cancel">Cancel</.button>
          </div>
        <% end %>
      </.form>
    </.page>
    <.confirm_dialog
      :if={@confirm}
      title={@confirm.title}
      description={@confirm.description}
      variant={@confirm.variant}
      confirm_label={@confirm.confirm_label}
      on_confirm={JS.push(@confirm.event, value: @confirm.meta)}
    />
    """
  end

  attr :provider, :map, required: true
  attr :settings, :map, required: true, doc: "stored or typed values that are not secret"
  attr :stored, :list, required: true, doc: "names of the stored secrets"

  defp credentials(assigns) do
    ~H"""
    <div :for={field <- @provider.fields}>
      <.input
        type={Atom.to_string(field.type)}
        id={"credential-#{field.name}"}
        name={"integration[credentials][#{field.name}]"}
        label={credential_label(field, @provider)}
        value={@settings[Atom.to_string(field.name)]}
        autocomplete="off"
        placeholder={credential_hint(field, @stored)}
        required={field.required and not stored?(field, @stored)}
      />
      <.input
        :if={stored?(field, @stored) and not field.required}
        type="checkbox"
        id={"clear-#{field.name}"}
        name={"integration[clear][#{field.name}]"}
        label={"Remove the saved #{field.label}"}
        value="false"
      />
    </div>
    """
  end

  attr :id, :string, required: true
  attr :group, :atom, required: true
  attr :options, :list, required: true
  attr :values, :map, required: true

  defp option_group(assigns) do
    {title, description} = @groups[assigns.group]
    set = Enum.count(assigns.options, &(assigns.values[Atom.to_string(&1.name)] not in [nil, ""]))
    assigns = assign(assigns, title: title, description: description, set: set)

    ~H"""
    <.disclosure id={@id} title={@title} badge={if @set > 0, do: count_label(@set)} open={@set > 0}>
      <:description>{@description}</:description>
      <div class="grid gap-x-4 gap-y-1 sm:grid-cols-2">
        <.option :for={option <- @options} option={option} values={@values} />
      </div>
    </.disclosure>
    """
  end

  attr :option, :map, required: true
  attr :values, :map, required: true

  defp option(assigns) do
    ~H"""
    <div class={@option.input == :textarea && "sm:col-span-2"}>
      <.input
        type={Atom.to_string(@option.input)}
        id={"option-#{@option.name}"}
        name={"integration[options][#{@option.name}]"}
        label={@option.label}
        value={@values[Atom.to_string(@option.name)]}
        aria-describedby={@option.hint && "option-#{@option.name}-hint"}
        {input_attrs(@option)}
      />
      <p
        :if={@option.hint}
        id={"option-#{@option.name}-hint"}
        class="-mt-1 mb-2 text-xs text-muted-foreground"
      >
        {@option.hint}
      </p>
    </div>
    """
  end

  @impl true
  def handle_event("select_provider", %{"integration" => %{"provider" => id}}, socket) do
    {:noreply, assign_form(socket, id)}
  end

  def handle_event("edit", %{"id" => id}, socket) do
    case Enum.find(socket.assigns.integrations, &(&1.id == id)) do
      nil -> {:noreply, not_found(socket)}
      integration -> {:noreply, assign_form(socket, integration.provider, integration)}
    end
  end

  def handle_event("cancel", _params, socket), do: {:noreply, assign_form(socket, nil)}

  def handle_event("save", %{"integration" => params}, socket) do
    params = Map.update(params, "clear", [], &checked/1)

    case socket.assigns.editing do
      nil ->
        with_limit(socket, "llm_write", @write_limit, fn ->
          saved(socket, params, LLM.create_integration(socket.assigns.project, params))
        end)

      %{id: id} ->
        with_integration(socket, id, "llm_write", @write_limit, fn integration ->
          saved(socket, params, LLM.update_integration(integration, params))
        end)
    end
  end

  def handle_event("activate", %{"id" => id}, socket) do
    with_integration(socket, id, "llm_write", @write_limit, fn integration ->
      {:ok, _active} = LLM.activate_integration(integration)
      load_integrations(socket)
    end)
  end

  def handle_event("delete", %{"id" => id}, socket) do
    with_integration(socket, id, "llm_write", @write_limit, fn integration ->
      :ok = LLM.delete_integration(integration)

      socket
      |> forget_test(id)
      |> load_integrations()
      |> assign_form(nil)
      |> put_flash(:info, "Integration removed")
    end)
  end

  def handle_event("test_connection", %{"id" => id}, socket) do
    with_integration(socket, id, "llm_test", @test_limit, fn integration ->
      user_id = socket.assigns.current_scope.user.id

      socket
      |> update(:tests, &Map.put(&1, id, :running))
      |> start_async({:test, id}, fn -> LLM.test_integration(integration, user_id) end)
    end)
  end

  @impl true
  def handle_async({:test, id}, result, socket) do
    outcome =
      case result do
        {:ok, results} -> results
        {:exit, _reason} -> [text: {:error, :call_failed}]
      end

    {:noreply, update(socket, :tests, &Map.put(&1, id, outcome))}
  end

  # ── Private ──────────────────────────────────────────────────────────────

  defp load_integrations(socket),
    do: assign(socket, :integrations, LLM.list_integrations(socket.assigns.project.id))

  defp saved(socket, _params, {:ok, integration}) do
    socket
    |> forget_test(integration.id)
    |> load_integrations()
    |> assign_form(nil)
    |> put_flash(:info, "Integration saved")
  end

  # Everything that the user typed stays in the form, except the secrets
  defp saved(socket, params, {:error, changeset}) do
    visible =
      for %{type: :text, name: name} <- socket.assigns.provider.fields, do: to_string(name)

    socket
    |> assign(:form, to_integration_form(params))
    |> assign(:settings, Map.take(params["credentials"] || %{}, visible))
    |> assign(:options, params["options"] || %{})
    |> assign(:errors, error_messages(changeset))
  end

  defp assign_form(socket, provider_id, integration \\ nil) do
    provider =
      case LLM.get_provider(provider_id) do
        {:ok, provider} -> provider
        {:error, :unknown_provider} -> nil
      end

    values =
      if integration,
        do: %{
          "name" => integration.name,
          "model" => integration.model,
          "base_url" => integration.base_url
        },
        else: %{}

    socket
    |> assign(:provider, provider)
    |> assign(:models, if(provider, do: LLM.list_models(provider), else: []))
    |> assign(:editing, provider && integration)
    |> assign(:settings, if(integration, do: integration.settings, else: %{}))
    |> assign(:options, if(integration, do: integration.options, else: %{}))
    |> assign(:errors, [])
    |> assign(:form, values |> Map.put("provider", provider_id) |> to_integration_form())
  end

  defp to_integration_form(values),
    do: values |> Map.take(~w(name provider model base_url)) |> to_form(as: :integration)

  # The names of the marked boxes
  defp checked(boxes), do: for({name, "true"} <- boxes, do: name)

  defp with_integration(socket, id, bucket, limit, fun) do
    case LLM.get_integration(socket.assigns.project.id, id) do
      nil -> {:noreply, not_found(socket)}
      integration -> with_limit(socket, bucket, limit, fn -> fun.(integration) end)
    end
  end

  defp not_found(socket),
    do: socket |> load_integrations() |> put_flash(:error, "Integration not found")

  defp with_limit(socket, bucket, limit, fun) do
    case ExRated.check_rate("#{bucket}:#{socket.assigns.project.id}", @rate_window_ms, limit) do
      {:ok, _count} ->
        {:noreply, fun.()}

      {:error, _limit} ->
        {:noreply, put_flash(socket, :error, "Too many requests — try again in a moment.")}
    end
  end

  defp forget_test(socket, id), do: update(socket, :tests, &Map.delete(&1, id))

  # ── Form ─────────────────────────────────────────────────────────────────

  defp grouped_options(provider) do
    for {group, _texts} <- @groups,
        options = Enum.filter(provider.options, &(&1.group == group)),
        options != [],
        do: {group, options}
  end

  defp input_attrs(%{input: :select, choices: choices}), do: [prompt: "Default", options: choices]
  defp input_attrs(%{input: :number}), do: [step: "any"]
  defp input_attrs(%{input: :textarea}), do: [rows: "2", class: "#{@textarea} font-mono"]
  defp input_attrs(_option), do: []

  defp example([{model, _about} | _]), do: model
  defp example([]), do: "Model ID"

  defp stored?(field, stored), do: Atom.to_string(field.name) in stored

  defp credential_label(%{required: true, label: label}, _provider), do: label

  defp credential_label(field, provider) do
    case Enum.find(provider.any_of, &(field.name in &1)) do
      nil -> "#{field.label} (optional)"
      [_alone] -> "#{field.label} (one way to sign in)"
      group -> "#{field.label} (another way, with the #{partners(provider, group, field)})"
    end
  end

  defp partners(provider, group, field) do
    provider.fields
    |> Enum.filter(&(&1.name in group and &1.name != field.name))
    |> Enum.map_join(" and ", & &1.label)
  end

  defp credential_hint(%{name: :headers} = field, stored),
    do: if(stored?(field, stored), do: "Leave empty to keep them", else: "X-Header: value")

  defp credential_hint(field, stored),
    do: if(stored?(field, stored), do: "Leave empty to keep it")

  defp count_label(1), do: "1 option set"
  defp count_label(count), do: "#{count} options set"

  defp error_messages(changeset) do
    changeset
    |> Ecto.Changeset.traverse_errors(&translate_error/1)
    |> Enum.flat_map(fn
      {field, messages} when field in [:credentials, :options] -> messages
      {field, messages} -> Enum.map(messages, &"#{Phoenix.Naming.humanize(field)} #{&1}")
    end)
  end

  # ── Result of a test ─────────────────────────────────────────────────────

  @abilities %{text: "Text", tools: "Tools", fields: "Answers with fields"}

  defp test_result(nil), do: [{"text-muted-foreground", "Not tested"}]
  defp test_result(:running), do: [{"text-muted-foreground", "Testing…"}]

  defp test_result(results) do
    case for {ability, {:error, reason}} <- results, do: {ability, reason} do
      [] ->
        [{"text-emerald-700", "Connection OK"}]

      # Nothing else was tried
      [text: reason] ->
        [{"text-destructive", failure(reason)}]

      failures ->
        for {ability, reason} <- failures,
            do: {"text-destructive", "#{@abilities[ability]}: #{failure(reason)}"}
    end
  end

  defp failure(:no_answer), do: "The model did not answer as it should"

  # The answer of the provider tells what to fix, such as a wrong model or address
  defp failure({:provider_refused, status, detail}), do: "HTTP #{status}: #{detail}"
  defp failure(reason), do: LLM.error_message(reason)

  @impl BlackboexWeb.Hooks.ConfirmDialog
  def build_confirm("delete", params) do
    %{
      title: "Remove #{params["name"]}?",
      description:
        "Its key is deleted. What uses AI in this project stops working when there is no other integration.",
      variant: :danger,
      confirm_label: "Remove",
      event: "delete",
      meta: Map.take(params, ["id"])
    }
  end

  def build_confirm(_action, _params), do: nil
end

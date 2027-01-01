defmodule BlackboexWeb.KnowledgeLive.Edit do
  @moduledoc "Creates a collection of documents, or changes how the search in it works."
  use BlackboexWeb, :live_view

  import BlackboexWeb.Components.Shared.ChoiceTiles
  import BlackboexWeb.Components.Shared.FormSection
  import BlackboexWeb.Components.Shared.Hint
  import BlackboexWeb.Components.Shared.Panel
  import BlackboexWeb.KnowledgeLive.Helpers

  alias Blackboex.Knowledge
  alias Blackboex.Knowledge.Collection
  alias Blackboex.LLM
  alias BlackboexWeb.KnowledgeLive.Starters

  @impl true
  def mount(params, _session, socket) do
    scope = socket.assigns.current_scope

    socket =
      assign(socket,
        base: project_path(scope, "/knowledge"),
        integrations_path: project_path(scope, "/settings/integrations"),
        integrations: integrations(scope.project.id),
        connected?: LLM.list_integrations(scope.project.id) != []
      )

    case socket.assigns.live_action do
      :new ->
        collection = %Collection{
          organization_id: scope.organization.id,
          project_id: scope.project.id
        }

        {:ok, start(socket, collection, starter_params(Starters.get(params["from"])))}

      :edit ->
        {:ok, with_collection(socket, params["id"], &start(socket, &1, collection_params(&1)))}
    end
  end

  # ── Events ───────────────────────────────────────────────────

  @impl true
  def handle_event("validate", %{"collection" => params}, socket),
    do: {:noreply, put_params(socket, Map.merge(socket.assigns.params, params))}

  def handle_event("choose", %{"field" => "search", "value" => "meaning"}, socket) do
    case socket.assigns.integrations do
      [{integration, _provider} | _more] ->
        {:noreply, change_params(socket, %{"integration_id" => integration.id, "model" => ""})}

      [] ->
        {:noreply, socket}
    end
  end

  def handle_event("choose", %{"field" => "search"}, socket),
    do: {:noreply, change_params(socket, %{"integration_id" => nil, "model" => nil})}

  def handle_event("save", %{"collection" => params}, socket) do
    params = Map.merge(socket.assigns.params, params)
    %{collection: collection, base: base, current_scope: scope} = socket.assigns

    result =
      if collection.id,
        do: Knowledge.update(collection, params),
        else: Knowledge.create(scope.project, params)

    case result do
      {:ok, saved} ->
        {:noreply,
         socket
         |> put_flash(
           :info,
           if(collection.id, do: "Settings saved.", else: "Collection created.")
         )
         |> push_navigate(to: "#{base}/#{saved.id}")}

      {:error, changeset} ->
        {:noreply, assign(socket, params: params, form: to_form(changeset, as: :collection))}
    end
  end

  # ── Render ───────────────────────────────────────────────────

  @impl true
  def render(assigns) do
    ~H"""
    <.page_header
      title={if @collection.id, do: "Settings of #{@collection.name}", else: "New collection"}
      back_path={@back}
      back_label="Back"
    >
      <:actions>
        <.button variant="outline" size="sm" navigate={@back}>Cancel</.button>
        <.button
          variant="primary"
          size="sm"
          type="submit"
          form="collection-form"
          data-testid="collection-save"
        >
          {if @collection.id, do: "Save changes", else: "Create collection"}
        </.button>
      </:actions>
    </.page_header>
    <.page>
      <.form
        for={@form}
        id="collection-form"
        phx-change="validate"
        phx-submit="save"
        autocomplete="off"
      >
        <.panel variant="divided" padding="none">
          <.form_section title="Documents" icon="hero-book-open" icon_class="text-accent-amber">
            <.input
              field={@form[:name]}
              label="Name"
              placeholder="Help for customers"
              phx-debounce="300"
            />
            <.input
              field={@form[:description]}
              label="What they are about"
              placeholder="Agents read this to know when to search here"
              phx-debounce="300"
            />
            <div class="max-w-72">
              <.input
                field={@form[:language]}
                type="select"
                label="Language of the documents"
                options={languages()}
              />
            </div>
            <.hint>
              With the right language, a question about "refunds" also finds "refund".
            </.hint>
          </.form_section>

          <.form_section title="Search" icon="hero-magnifying-glass" icon_class="text-accent-sky">
            <div class="space-y-4">
              <.choice_tiles
                options={[
                  {"words", "By words", "hero-language"},
                  {"meaning", "By words and meaning", "hero-light-bulb"}
                ]}
                selected={if @meaning?, do: "meaning", else: "words"}
                disabled={if @integrations == [], do: ["meaning"], else: []}
                event="choose"
                field="search"
                label="How to search"
                cols="2"
              />
              <.hint :if={!@meaning? and @integrations != []}>
                Works right away, with no AI provider. With the meaning, "money back" also finds
                "refund".
              </.hint>
              <.hint :if={@integrations == []}>
                Works right away. The search by meaning needs an AI provider that has it{if @connected?,
                  do: ", and the ones of this project do not have it"}: <.link
                  navigate={@integrations_path}
                  class="link-primary"
                >connect one</.link>.
              </.hint>

              <div :if={@meaning?} class="grid gap-x-4 sm:grid-cols-2" data-role="meaning">
                <.input
                  field={@form[:integration_id]}
                  type="select"
                  label="Integration"
                  options={
                    for {integration, _provider} <- @integrations,
                        do: {integration.name, integration.id}
                  }
                />
                <.input
                  field={@form[:model]}
                  label="Model"
                  list="embedding-models"
                  placeholder={example(@models)}
                  phx-debounce="300"
                />
                <datalist id="embedding-models">
                  <option :for={{model, about} <- @models} value={model}>{about}</option>
                </datalist>
              </div>
              <.hint :if={@meaning?}>
                The provider receives the text of the documents once, and then each question.
              </.hint>
              <.hint :if={@reads_again?} tone="warning">
                Every document is read again when you save. Meanwhile, the search by words works.
              </.hint>
            </div>
          </.form_section>
        </.panel>
      </.form>
    </.page>
    """
  end

  # ── Data ─────────────────────────────────────────────────────

  defp start(socket, collection, params) do
    base = socket.assigns.base

    socket
    |> assign(
      page_title: if(collection.id, do: "Settings", else: "New collection"),
      collection: collection,
      back: if(collection.id, do: "#{base}/#{collection.id}", else: "#{base}/new")
    )
    |> put_params(params)
  end

  defp starter_params(nil), do: %{"name" => "", "_unused_name" => ""}

  defp starter_params(starter),
    do: %{"name" => starter.name, "description" => starter.description}

  defp collection_params(collection) do
    for field <- [:name, :description, :language, :integration_id, :model],
        into: %{},
        do: {to_string(field), Map.get(collection, field)}
  end

  defp change_params(socket, changes),
    do: put_params(socket, Map.merge(socket.assigns.params, changes))

  defp put_params(socket, params) do
    %{collection: collection, integrations: integrations} = socket.assigns
    changeset = Knowledge.change(collection, params)
    integration_id = Ecto.Changeset.get_field(changeset, :integration_id)
    model = Ecto.Changeset.get_field(changeset, :model)

    {_integration, provider} =
      Enum.find(integrations, {nil, nil}, &(elem(&1, 0).id == integration_id))

    assign(socket,
      params: params,
      form: to_form(changeset, as: :collection),
      meaning?: integration_id != nil,
      models: if(provider, do: LLM.list_embedding_models(provider), else: []),
      reads_again?:
        collection.id != nil and
          {integration_id, model} != {collection.integration_id, collection.model}
    )
  end

  # Only the ones whose provider knows the meaning of texts
  defp integrations(project_id) do
    for integration <- LLM.list_integrations(project_id),
        {:ok, provider} <- [LLM.get_provider(integration.provider)],
        LLM.embeds?(provider),
        do: {integration, provider}
  end

  defp languages do
    for(
      language <- Knowledge.languages(),
      language != "simple",
      do: {String.capitalize(language), language}
    ) ++
      [{"Another one, or many", "simple"}]
  end

  defp example([{model, _about} | _more]), do: model
  defp example([]), do: "The name of the model"
end

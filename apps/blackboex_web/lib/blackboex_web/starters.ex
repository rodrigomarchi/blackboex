defmodule BlackboexWeb.Starters do
  @moduledoc """
  The ways to start a thing of each kind: what an empty list and `/new` show. `/new/<id>` makes
  the thing from one of them, and `blank` is the one from nothing. The tables and the collections
  have their own screen for that step, and the others only need a name (`create/4`).

  A starter with `:category` is something ready, and there are many. One with `:ask` has a text
  for AI, and one with `:to` opens another screen.
  """

  alias Blackboex.Agent
  alias Blackboex.Apis
  alias Blackboex.FlowAgent
  alias Blackboex.Flows
  alias Blackboex.Interfaces
  alias Blackboex.PageAgent
  alias Blackboex.Pages
  alias Blackboex.PlaygroundAgent
  alias Blackboex.Playgrounds
  alias Blackboex.Projects
  alias Blackboex.Samples.Manifest
  alias BlackboexWeb.Areas
  alias BlackboexWeb.KnowledgeLive
  alias BlackboexWeb.TableLive
  alias BlackboexWeb.Things

  @type starter :: %{
          required(:id) => String.t(),
          required(:name) => String.t(),
          required(:about) => String.t(),
          required(:icon) => String.t(),
          required(:color) => String.t(),
          optional(:category) => String.t(),
          optional(:ask) => String.t(),
          optional(:to) => String.t(),
          optional(atom()) => term()
        }

  @typedoc "What the person wrote. A page can go inside another one."
  @type answers :: %{
          required(:name) => String.t(),
          optional(:text) => String.t(),
          optional(:parent_id) => Ecto.UUID.t() | nil
        }

  @about %{
    projects: %{
      lead: "A place for each subject",
      text:
        "A project has its own flows, APIs, pages and data, and its own people. What is in one does not see the others."
    },
    flows: %{
      lead: "Steps that work by themselves",
      text:
        "A flow starts with a call, a form, a chat or the clock. Each step does one thing and gives it to the next one."
    },
    apis: %{
      lead: "An address that answers what you need",
      text:
        "Say what it receives and what it gives. The code, the tests and the documentation are written for you, and you can change them."
    },
    playgrounds: %{
      lead: "Try an idea in code",
      text:
        "Write some Elixir, run it and see what comes out. It can read your tables, and call your flows and APIs."
    },
    pages: %{
      lead: "Write what the project needs to remember",
      text:
        "Notes, plans and instructions, with tables and diagrams. Chats and flows can search in them for an answer."
    },
    forms: %{
      lead: "Ask people, and a flow does the rest",
      text:
        "Share a link. Each answer starts a flow. These ones come ready, with a table that keeps the answers:"
    },
    chats: %{
      lead: "Talk with people, with AI and your data",
      text:
        "Share a link. Each message starts a flow, and what the flow gives is the reply. These ones come ready:"
    },
    tables: %{
      lead: "Keep data in your project",
      text:
        "Flows, agents and APIs read and write the same tables, and you see every row here. Pick a starting point:"
    },
    knowledge: %{
      lead: "Answers that come from your documents",
      text:
        "Put files, pages and texts together. Chats and flows search in them, and each answer says which document it used. What are yours about?"
    }
  }

  @doc "What the things of a kind are for, for who has none."
  @spec about(Things.kind()) :: %{lead: String.t(), text: String.t()}
  def about(kind), do: Map.fetch!(@about, kind)

  @spec all(Things.kind()) :: [starter()]
  def all(:projects), do: [blank("New project", "Empty, and only you are in it")]

  def all(:flows) do
    [
      describe(
        "When an order arrives, save it in a table and, if it is above 500, ask a person to approve it."
      ),
      blank("Empty flow", "A blank canvas, to put the steps yourself"),
      %{
        id: "import",
        name: "From a file",
        about: "A flow that somebody copied from another project or installation",
        icon: "hero-arrow-up-tray",
        color: "accent-sky",
        to: "import"
      }
    ] ++ ready(:flows, Manifest.list_by_kind(:flow))
  end

  def all(:apis) do
    [
      describe(
        "Receives a list of products with prices, and gives the total, the average and the most expensive one."
      ),
      blank("Empty API", "A function that answers ok, to write by hand")
    ] ++ ready(:apis, Manifest.list_by_kind(:api))
  end

  # The code of some examples calls a flow of the Examples project
  def all(:playgrounds) do
    examples = Enum.reject(Manifest.list_by_kind(:playground), &is_map_key(&1, :flow_sample_uuid))

    [
      describe(
        "Read the table Orders and print how much each customer spent, the biggest first."
      ),
      blank("Empty playground", "A blank editor")
    ] ++ ready(:playgrounds, examples)
  end

  def all(:pages) do
    [
      describe("The steps to welcome a new customer, with who does each one and until when."),
      blank("Empty page", "A blank page")
    ] ++ Enum.map(Pages.starters(), &from_domain/1)
  end

  def all(:forms), do: Enum.map(Interfaces.starters("form"), &from_domain/1)
  def all(:chats), do: Enum.map(Interfaces.starters("chat"), &from_domain/1)

  def all(:tables) do
    Enum.map(TableLive.Starters.all(), &from_domain/1) ++
      [blank("Your own columns", "Choose the name and the type of each one")]
  end

  def all(:knowledge) do
    KnowledgeLive.Starters.all() ++
      [blank("Something else", "Any documents that belong together")]
  end

  @spec get(Things.kind(), String.t()) :: starter() | nil
  def get(kind, id), do: Enum.find(all(kind), &(&1.id == id))

  @doc """
  Makes the thing. An error is the changeset, a text for the person or a reason. AI works on a
  starter with `:ask` after the thing exists, so the person sees it in the editor.
  """
  @spec create(Things.kind(), map(), starter(), answers()) ::
          {:ok, Things.thing()} | {:error, term()}
  def create(:projects, scope, _starter, %{name: name}) do
    with {:ok, %{project: project}} <-
           Projects.create_project(scope.organization, scope.user, %{name: name}),
         do: {:ok, project}
  end

  def create(:forms, scope, starter, %{name: name}),
    do: interface(scope, "form", starter.id, name)

  def create(:chats, scope, starter, %{name: name}),
    do: interface(scope, "chat", starter.id, name)

  def create(kind, scope, starter, answers) do
    attrs = %{
      organization_id: scope.organization.id,
      project_id: scope.project.id,
      user_id: scope.user.id
    }

    with {:ok, thing} <- make(kind, starter, attrs, answers),
         :ok <- ask(kind, thing, scope, starter, answers),
         do: {:ok, thing}
  end

  defp make(:flows, %{category: _ready} = starter, attrs, answers) do
    attrs
    |> Map.merge(%{name: answers.name, description: starter.about})
    |> Flows.create_flow_from_template(starter.id)
  end

  defp make(:flows, starter, attrs, answers),
    do: Flows.create_flow(Map.merge(attrs, described(starter, answers)))

  defp make(:apis, %{category: _ready} = starter, attrs, answers) do
    attrs
    |> Map.merge(%{name: answers.name, description: starter.about})
    |> Apis.create_api_from_template(starter.id)
  end

  defp make(:apis, starter, attrs, answers),
    do: Apis.create_api_with_files(Map.merge(attrs, described(starter, answers)))

  defp make(:playgrounds, starter, attrs, answers) do
    description = if starter[:category], do: starter.about

    attrs
    |> Map.merge(%{name: answers.name, description: description, code: starter[:code] || ""})
    |> Playgrounds.create_playground()
  end

  defp make(:pages, starter, attrs, answers) do
    attrs
    |> Map.merge(%{
      title: answers.name,
      content: starter[:content] || "",
      parent_id: answers[:parent_id]
    })
    |> Pages.create_page()
  end

  defp described(%{ask: _example}, answers), do: %{name: answers.name, description: answers.text}
  defp described(_blank, answers), do: %{name: answers.name}

  defp ask(kind, thing, scope, %{ask: _example}, %{text: text}) do
    case start_ai(kind, thing, scope, text) do
      {:ok, _started} -> :ok
      {:error, _reason} -> {:error, "AI could not start. The new one is in the list, without it."}
    end
  end

  defp ask(_kind, _thing, _scope, _starter, _answers), do: :ok

  defp start_ai(:flows, flow, scope, text), do: FlowAgent.start(flow, scope, text)
  defp start_ai(:apis, api, scope, text), do: Agent.start_edit(api, scope, text)

  defp start_ai(:playgrounds, playground, scope, text),
    do: PlaygroundAgent.start(playground, scope, text)

  defp start_ai(:pages, page, scope, text), do: PageAgent.start(page, scope, text)

  defp interface(scope, kind, id, name),
    do: Interfaces.create_from_starter(scope.project, scope.user, kind, id, %{name: name})

  defp ready(kind, templates) do
    color = Areas.get(kind).color
    icon = Areas.get(kind).icon

    for template <- templates do
      template
      |> Map.merge(%{about: template.description, color: color, icon: template[:icon] || icon})
    end
  end

  defp describe(example) do
    %{
      id: "describe",
      name: "Describe it",
      about: "Say what you need, and AI makes the first version",
      icon: "hero-sparkles",
      color: "accent-violet",
      ask: example
    }
  end

  defp from_domain(starter), do: Map.put(starter, :about, starter.description)

  defp blank(name, about),
    do: %{id: "blank", name: name, about: about, icon: "hero-plus", color: "primary"}
end

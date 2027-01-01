defmodule Blackboex.Samples.Page do
  @moduledoc """
  The guide: the documentation of the product, one page for each feature.

  The text of a page is in `priv/samples/guide/<id>.md`. `Blackboex.Samples.GuideContent` explains
  how it points to samples and screens. `screens` has the addresses that the page explains, inside
  a project or an organization: the Guide link of each screen opens its page.

  `Blackboex.Samples.GuideTest` and `BlackboexWeb.GuideTest` fail when the product changes and the
  guide does not: a screen, a step or a setting without a page, or a button that does not exist.
  """

  alias Blackboex.Samples.Id

  # In the order to read them. `under` is the page above, by default the first one
  @pages [
    %{
      id: "welcome",
      title: "Welcome to Blackboex",
      description: "What you can build here, and where to start",
      icon: "hero-home",
      color: "accent-blue",
      category: "Start here",
      screens: ["/projects"]
    },
    %{
      id: "first_automation",
      title: "Your first automation",
      description: "A form, a decision and a table, working in five minutes",
      icon: "hero-rocket-launch",
      color: "accent-emerald",
      category: "Start here"
    },
    %{
      id: "flows",
      title: "Flows",
      description: "Automations that you see: steps, connected in the order they run",
      icon: "hero-arrow-path",
      color: "accent-violet",
      category: "Automate",
      screens: ["/flows"]
    },
    %{
      id: "flow_steps",
      under: "flows",
      title: "Every step of a flow",
      description: "What each one does, and when to use it",
      icon: "hero-squares-plus",
      color: "accent-violet",
      category: "Automate"
    },
    %{
      id: "flow_data",
      under: "flows",
      title: "Data inside a flow",
      description: "How a value goes from one step to the next",
      icon: "hero-variable",
      color: "accent-violet",
      category: "Automate"
    },
    %{
      id: "flow_ai",
      under: "flows",
      title: "The AI step",
      description: "A model that answers, uses tools and asks a person first",
      icon: "hero-sparkles",
      color: "accent-purple",
      category: "Automate"
    },
    %{
      id: "flow_webhooks",
      under: "flows",
      title: "Webhooks",
      description: "Other systems start a flow, and continue one that waits",
      icon: "hero-bolt",
      color: "accent-orange",
      category: "Automate"
    },
    %{
      id: "flow_repair",
      under: "flows",
      title: "Find and repair problems",
      description: "See each run, test a step, go back a version, or let the AI fix it",
      icon: "hero-wrench-screwdriver",
      color: "accent-red",
      category: "Automate"
    },
    %{
      id: "flow_copies",
      under: "flows",
      title: "Copy and send flows",
      description:
        "From a test project to the real one, or to a file, with all that a flow needs",
      icon: "hero-paper-airplane",
      color: "accent-sky",
      category: "Automate",
      screens: ["/flows/import"]
    },
    %{
      id: "flow_quality",
      under: "flows",
      title: "Test the answers",
      description: "Know if a change made the answers of a flow better or worse",
      icon: "hero-check-badge",
      color: "accent-violet",
      category: "Automate",
      screens: ["/flows/:id/quality"]
    },
    %{
      id: "schedules",
      title: "Schedules",
      description: "Flows that run by themselves",
      icon: "hero-calendar-days",
      color: "accent-cyan",
      category: "Automate",
      screens: ["/schedules"]
    },
    %{
      id: "forms",
      title: "Forms",
      description: "A page where people fill in fields and start a flow",
      icon: "hero-clipboard-document-list",
      color: "accent-rose",
      category: "People",
      screens: ["/forms"]
    },
    %{
      id: "chats",
      title: "Chats",
      description: "A page where people talk with a flow",
      icon: "hero-chat-bubble-left-right",
      color: "accent-violet",
      category: "People",
      screens: ["/chats"]
    },
    %{
      id: "other_sites",
      title: "In your site",
      description: "Forms and chats inside the site that you have",
      icon: "hero-window",
      color: "accent-orange",
      category: "People",
      screens: []
    },
    %{
      id: "approvals",
      title: "Approvals",
      description: "Flows that wait for the decision of a person",
      icon: "hero-hand-raised",
      color: "accent-sky",
      category: "People",
      screens: ["/approvals"]
    },
    %{
      id: "tables",
      title: "Tables",
      description: "The data that people, flows, AI and APIs share",
      icon: "hero-table-cells",
      color: "accent-teal",
      category: "Build",
      screens: ["/tables"]
    },
    %{
      id: "files",
      title: "Files",
      description: "Photos, PDF and documents that people, flows and AI use",
      icon: "hero-paper-clip",
      color: "accent-emerald",
      category: "Build",
      screens: ["/files"]
    },
    %{
      id: "knowledge",
      title: "Knowledge",
      description: "Answers that come from your documents, with their names",
      icon: "hero-book-open",
      color: "accent-amber",
      category: "Build",
      screens: ["/knowledge"]
    },
    %{
      id: "apis",
      title: "APIs",
      description: "Describe an endpoint, and the AI writes, tests and documents it",
      icon: "hero-cube",
      color: "accent-blue",
      category: "Build",
      screens: ["/apis"]
    },
    %{
      id: "api_test_publish",
      under: "apis",
      title: "Publish and call an API",
      description: "Keys, versions, limits and numbers",
      icon: "hero-key",
      color: "accent-blue",
      category: "Build",
      screens: ["/settings/api-keys"]
    },
    %{
      id: "playgrounds",
      title: "Playgrounds",
      description: "A place to run a few lines of Elixir",
      icon: "hero-code-bracket",
      color: "accent-emerald",
      category: "Build",
      screens: ["/playgrounds"]
    },
    %{
      id: "pages_doc",
      title: "Pages",
      description: "The notes and documents of a project, next to what they describe",
      icon: "hero-document-text",
      color: "accent-sky",
      category: "Build",
      screens: ["/pages"]
    },
    %{
      id: "ai_agents",
      title: "Build with AI",
      description: "Ask in the chat of an editor, review the change, and accept it",
      icon: "hero-chat-bubble-oval-left-ellipsis",
      color: "accent-purple",
      category: "Build"
    },
    %{
      id: "overview",
      title: "See how a project is doing",
      description: "What needs you now, what runs next, and how much it works",
      icon: "hero-home",
      color: "accent-blue",
      category: "Project",
      screens: ["/", "/usage"]
    },
    %{
      id: "ai_providers",
      title: "Connect an AI provider",
      description: "Your key, or a model on your own machine",
      icon: "hero-cpu-chip",
      color: "accent-violet",
      category: "Project",
      screens: ["/settings/integrations"]
    },
    %{
      id: "ai_spending",
      title: "Limit what AI can spend",
      description: "What each flow, chat and agent cost, and a limit for each month",
      icon: "hero-currency-dollar",
      color: "accent-emerald",
      category: "Project",
      screens: ["/usage/spending"]
    },
    %{
      id: "env_vars",
      title: "Env vars",
      description: "Passwords and settings that never appear in the code",
      icon: "hero-variable",
      color: "accent-orange",
      category: "Project",
      screens: ["/settings/env-vars"]
    },
    %{
      id: "people",
      title: "Projects and people",
      description: "Who can see and change what",
      icon: "hero-user-group",
      color: "accent-blue",
      category: "Project",
      screens: ["/members", "/settings", "/settings/members"]
    },
    %{
      id: "two_steps",
      title: "Login in two steps",
      description: "A code of your phone, after the password",
      icon: "hero-device-phone-mobile",
      color: "accent-violet",
      category: "Project",
      screens: []
    },
    %{
      id: "activity",
      title: "Activity",
      description: "Who did what in the organization, and when",
      icon: "hero-queue-list",
      color: "accent-blue",
      category: "Project",
      screens: ["/activity"]
    },
    %{
      id: "self_hosting",
      title: "Run it on your server",
      description: "Address, email, updates and backups",
      icon: "hero-server-stack",
      color: "accent-cyan",
      category: "Project"
    },
    %{
      id: "examples",
      title: "All the examples",
      description: "Everything in this project that you can open, run and copy",
      icon: "hero-gift",
      color: "accent-rose",
      category: "Start here"
    }
  ]

  @folder Path.expand("../../../priv/samples/guide", __DIR__)
  @texts (for %{id: id} <- @pages, into: %{} do
            file = Path.join(@folder, "#{id}.md")
            @external_resource file
            {id, File.read!(file)}
          end)

  @spec list() :: [map()]
  def list do
    @pages
    |> Enum.with_index()
    |> Enum.map(fn {page, position} -> sample(page, position) end)
  end

  defp sample(page, position) do
    page
    |> Map.delete(:under)
    |> Map.merge(%{
      kind: :page,
      sample_uuid: Id.uuid(:page, page.id),
      parent_sample_uuid: parent(page),
      name: page.title,
      screens: Map.get(page, :screens, []),
      position: position,
      content: Map.fetch!(@texts, page.id)
    })
  end

  defp parent(%{id: "welcome"}), do: nil
  defp parent(page), do: Id.uuid(:page, Map.get(page, :under, "welcome"))
end
